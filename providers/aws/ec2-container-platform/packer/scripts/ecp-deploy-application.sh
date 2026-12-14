#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
for command in aws docker curl jq; do command -v "$command" >/dev/null 2>&1 || { echo "$command is required." >&2; exit 1; }; done
docker compose version >/dev/null 2>&1 || { echo "Docker Compose plugin is required." >&2; exit 1; }
get_param() { aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/$1" --query Parameter.Value --output text; }
BLUE_PORT="$(get_param blue-port)"
GREEN_PORT="$(get_param green-port)"
CONTAINER_PORT="$(get_param container-port)"
HEALTH_PATH="$(get_param health-check-path)"
for port in "$BLUE_PORT" "$GREEN_PORT" "$CONTAINER_PORT"; do
  if [[ ! "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
    echo "Invalid port in runtime SSM configuration." >&2
    exit 1
  fi
done
[[ "$BLUE_PORT" != "$GREEN_PORT" ]] || { echo "Blue and green ports must be distinct." >&2; exit 1; }
[[ "$HEALTH_PATH" =~ ^/[A-Za-z0-9/_-]+$ && "$HEALTH_PATH" != *".."* ]] || { echo "Invalid application health path." >&2; exit 1; }
if [[ "$TARGET_SLOT" == blue ]]; then HOST_PORT="$BLUE_PORT"; else HOST_PORT="$GREEN_PORT"; fi
SLOT_DIR="$APP_DIR/$TARGET_SLOT"
COMPOSE_SOURCE="/usr/local/share/ecp-deploy/docker-compose.yml"
if [[ "$OPERATION" == migrate ]]; then
  [[ -f "$SLOT_DIR/.deployment-version" && -f "$SLOT_DIR/.deployment-image" ]] || { echo "Migration requires a deployed candidate slot." >&2; exit 1; }
  [[ "$(cat "$SLOT_DIR/.deployment-version")" == "$VERSION" && "$(cat "$SLOT_DIR/.deployment-image")" == "$IMAGE_URI" ]] || { echo "Migration image/version must match the deployed candidate slot." >&2; exit 1; }
fi
[[ -r "$COMPOSE_SOURCE" ]] || { echo "Trusted platform Compose file is missing." >&2; exit 1; }
install -d -o root -g root -m 0700 "$SLOT_DIR"
TMP_ENV="$SLOT_DIR/.env.tmp.$$"
TMP_COMPOSE="$SLOT_DIR/docker-compose.yml.tmp.$$"
VERSION_TMP="$SLOT_DIR/.deployment-version.tmp.$$"
IMAGE_TMP="$SLOT_DIR/.deployment-image.tmp.$$"
DOCKER_CONFIG=""
cleanup() {
  if [[ -n "$DOCKER_CONFIG" ]]; then docker logout "${IMAGE_REPOSITORY%%/*}" >/dev/null 2>&1 || true; rm -rf "$DOCKER_CONFIG"; fi
  rm -f "$TMP_ENV" "$TMP_COMPOSE" "$VERSION_TMP" "$IMAGE_TMP"
}
trap cleanup EXIT
aws ssm get-parameter --region "$AWS_REGION" --name "$ENV_PARAMETER_NAME" --with-decryption --query Parameter.Value --output text > "$TMP_ENV"
[[ -s "$TMP_ENV" ]] || { echo "Empty application environment parameter." >&2; exit 1; }
install -m 0600 "$COMPOSE_SOURCE" "$TMP_COMPOSE"
chmod 0600 "$TMP_ENV" "$TMP_COMPOSE"
mv -f "$TMP_ENV" "$SLOT_DIR/.env"
mv -f "$TMP_COMPOSE" "$SLOT_DIR/docker-compose.yml"
export DOCKER_IMAGE="$IMAGE_URI" CONTAINER_NAME="$SERVICE_NAME-$TARGET_SLOT" HOST_PORT CONTAINER_PORT
REGISTRY="${IMAGE_REPOSITORY%%/*}"
REGISTRY_AUTH="$(aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/registry-auth" --with-decryption --query Parameter.Value --output text)"
REGISTRY_USER="$(jq -er '.username | select(type == "string" and length > 0)' <<<"$REGISTRY_AUTH")"
REGISTRY_PASSWORD="$(jq -er '.password | select(type == "string" and length > 0)' <<<"$REGISTRY_AUTH")"
unset REGISTRY_AUTH
DOCKER_CONFIG="$(mktemp -d)"
export DOCKER_CONFIG
chmod 0700 "$DOCKER_CONFIG"
printf '%s' "$REGISTRY_PASSWORD" | docker login "$REGISTRY" --username "$REGISTRY_USER" --password-stdin >/dev/null
unset REGISTRY_PASSWORD
docker compose --project-name "$SERVICE_NAME-$TARGET_SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" pull app migrate
docker logout "$REGISTRY" >/dev/null 2>&1 || true
rm -rf "$DOCKER_CONFIG"
DOCKER_CONFIG=""
unset DOCKER_CONFIG
if [[ "$OPERATION" == migrate ]]; then
  docker compose --project-name "$SERVICE_NAME-$TARGET_SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" config --services | grep -qx migrate || { echo "Migration was enabled but the Compose project has no migrate service." >&2; exit 1; }
  docker compose --project-name "$SERVICE_NAME-$TARGET_SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" run --rm --no-deps migrate
  echo "One-time database migration completed for $SERVICE_NAME ($TARGET_SLOT)."
  exit 0
fi
docker compose --project-name "$SERVICE_NAME-$TARGET_SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" up -d --no-deps --force-recreate app
RUNNING="$(docker inspect --format '{{.State.Running}}' "$CONTAINER_NAME")"
[[ "$RUNNING" == true ]] || { docker logs --tail 100 "$CONTAINER_NAME" >&2 || true; echo "Application container is not running." >&2; exit 1; }
DEADLINE=$((SECONDS + 120))
until curl --fail --silent --show-error "http://127.0.0.1:$HOST_PORT$HEALTH_PATH" >/dev/null; do
  if (( SECONDS >= DEADLINE )); then docker logs --tail 100 "$CONTAINER_NAME" >&2 || true; echo "Application readiness timed out for $TARGET_SLOT." >&2; exit 1; fi
  sleep 3
done
IMDS="http://169.254.169.254/latest"
TOKEN="$(curl -fsS --connect-timeout 2 --max-time 5 -X PUT "$IMDS/api/token" -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
INSTANCE_ID="$(curl -fsS --connect-timeout 2 --max-time 5 -H "X-aws-ec2-metadata-token: $TOKEN" "$IMDS/meta-data/instance-id")"
[[ "$INSTANCE_ID" =~ ^i-[a-f0-9]+$ ]] || { echo "Invalid EC2 instance ID from IMDS." >&2; exit 1; }
if [[ "$TARGET_SLOT" == blue ]]; then PUBLIC_TG="$(get_param public-blue-target-group-arn)"; INTERNAL_TG="$(get_param internal-blue-target-group-arn)"; else PUBLIC_TG="$(get_param public-green-target-group-arn)"; INTERNAL_TG="$(get_param internal-green-target-group-arn)"; fi
for arn in "$PUBLIC_TG" "$INTERNAL_TG"; do
  [[ "$arn" =~ ^arn:aws:elasticloadbalancing:${AWS_REGION}:[0-9]{12}:targetgroup/[A-Za-z0-9-]+/[A-Fa-f0-9]+$ ]] || { echo "Invalid slot target group ARN." >&2; exit 1; }
  aws elbv2 register-targets --region "$AWS_REGION" --target-group-arn "$arn" --targets "Id=$INSTANCE_ID"
done
printf '%s\n' "$VERSION" > "$VERSION_TMP"
printf '%s\n' "$IMAGE_URI" > "$IMAGE_TMP"
chmod 0600 "$VERSION_TMP" "$IMAGE_TMP"
mv -f "$VERSION_TMP" "$SLOT_DIR/.deployment-version"
mv -f "$IMAGE_TMP" "$SLOT_DIR/.deployment-image"
echo "Slot $TARGET_SLOT is ready and both application target groups are registered."
