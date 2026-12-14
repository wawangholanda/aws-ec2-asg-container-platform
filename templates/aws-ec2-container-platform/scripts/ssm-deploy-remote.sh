#!/usr/bin/env bash
# Deploy one non-production-active slot with isolated runtime files.
set -Eeuo pipefail
IMAGE_REF="$1"
PARAMETER_NAME="$2"
SLOT="$3"
AWS_REGION="$4"
SERVICE_NAME="$5"
APP_DIR="$6"
COMPOSE_B64="$7"
RUNTIME_PATH="${8:-/ec2-container-platform/services/$SERVICE_NAME/runtime}"
VERSION="${9:?Release version is required}"
MODE="${10:-deploy}"

case "$SLOT" in blue|green) ;; *) echo "Invalid slot: $SLOT" >&2; exit 2 ;; esac
case "$MODE" in deploy|migrate) ;; *) echo "Invalid deployment mode: $MODE" >&2; exit 2 ;; esac
[[ "$VERSION" =~ ^[A-Za-z0-9._+-]+$ ]] || { echo "Invalid release version." >&2; exit 2; }
[[ "$IMAGE_REF" =~ @sha256:[a-f0-9]{64}$ ]] || { echo "IMAGE_REF must be an immutable sha256 digest." >&2; exit 2; }
ROOT="${RUNTIME_PATH%/runtime}"
case "$PARAMETER_NAME" in "$ROOT/staging/app/env"|"$ROOT/production/app/env") ;; *) echo "Invalid environment parameter path" >&2; exit 2 ;; esac
for c in aws docker base64 curl jq; do command -v "$c" >/dev/null || { echo "$c is required" >&2; exit 1; }; done
docker compose version >/dev/null 2>&1 || { echo "Docker Compose plugin is required" >&2; exit 1; }

get_param() {
 aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/$1" --query Parameter.Value --output text
}
BLUE_PORT="$(get_param blue-port)"
GREEN_PORT="$(get_param green-port)"
CONTAINER_PORT="$(get_param container-port)"
HEALTH_PATH="$(get_param health-check-path)"
for p in "$BLUE_PORT" "$GREEN_PORT" "$CONTAINER_PORT"; do
 if [[ ! "$p" =~ ^[0-9]+$ ]] || (( p <= 0 || p > 65535 )); then
  echo "Invalid port in runtime SSM" >&2
  exit 1
 fi
done
[[ "$BLUE_PORT" != "$GREEN_PORT" ]] || { echo "Blue and Green host ports must differ" >&2; exit 1; }
[[ "$HEALTH_PATH" == /* ]] || { echo "Invalid app health path" >&2; exit 1; }
if [[ "$SLOT" == blue ]]; then HOST_PORT="$BLUE_PORT"; else HOST_PORT="$GREEN_PORT"; fi

SLOT_DIR="$APP_DIR/$SLOT"
install -d -o root -g root -m 0700 "$SLOT_DIR"
umask 077
TMP_ENV="$SLOT_DIR/.env.tmp.$$"
TMP_COMPOSE="$SLOT_DIR/docker-compose.yml.tmp.$$"
trap 'rm -f "$TMP_ENV" "$TMP_COMPOSE" "${VERSION_TMP:-}"' EXIT
aws ssm get-parameter --region "$AWS_REGION" --name "$PARAMETER_NAME" --with-decryption --query Parameter.Value --output text > "$TMP_ENV"
[[ -s "$TMP_ENV" ]] || { echo "Empty environment parameter: $PARAMETER_NAME" >&2; exit 1; }
printf '%s' "$COMPOSE_B64" | base64 -d > "$TMP_COMPOSE"
chmod 0600 "$TMP_ENV" "$TMP_COMPOSE"
mv -f "$TMP_ENV" "$SLOT_DIR/.env"
mv -f "$TMP_COMPOSE" "$SLOT_DIR/docker-compose.yml"
chmod 0600 "$SLOT_DIR/.env" "$SLOT_DIR/docker-compose.yml"

export DOCKER_IMAGE="$IMAGE_REF" CONTAINER_NAME="$SERVICE_NAME-$SLOT" HOST_PORT CONTAINER_PORT
# Harbor credentials are read from a SecureString at runtime and kept in a
# temporary Docker config directory; never place credentials in SSM command text.
REGISTRY="${IMAGE_REF%%/*}"
REGISTRY_AUTH="$(aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/registry-auth" --with-decryption --query Parameter.Value --output text)"
REGISTRY_USER="$(jq -er '.username | select(type == "string" and length > 0)' <<<"$REGISTRY_AUTH")"
REGISTRY_PASSWORD="$(jq -er '.password | select(type == "string" and length > 0)' <<<"$REGISTRY_AUTH")"
unset REGISTRY_AUTH
DOCKER_CONFIG="$(mktemp -d)"
export DOCKER_CONFIG
cleanup_docker_auth() {
  if [[ -n "${DOCKER_CONFIG:-}" ]]; then
    docker logout "$REGISTRY" >/dev/null 2>&1 || true
    rm -rf "$DOCKER_CONFIG"
  fi
  rm -f "$TMP_ENV" "$TMP_COMPOSE"
}
trap cleanup_docker_auth EXIT
printf '%s' "$REGISTRY_PASSWORD" | docker login "$REGISTRY" --username "$REGISTRY_USER" --password-stdin >/dev/null
unset REGISTRY_PASSWORD

echo "Pulling $IMAGE_REF for slot $SLOT"
docker compose --project-name "$SERVICE_NAME-$SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" pull app migrate
docker logout "$REGISTRY" >/dev/null 2>&1 || true
rm -rf "$DOCKER_CONFIG"
unset DOCKER_CONFIG
if [[ "$MODE" == migrate ]]; then
  docker compose --project-name "$SERVICE_NAME-$SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" config --services | grep -qx migrate || {
    echo "Migration was enabled but the Compose project has no migrate service." >&2
    exit 1
  }
  echo "Running the one-time database migration for $SERVICE_NAME ($SLOT) on this single instance."
  docker compose --project-name "$SERVICE_NAME-$SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" run --rm --no-deps migrate
  echo "Database migration completed successfully."
  exit 0
fi
echo "Starting $CONTAINER_NAME on $HOST_PORT"
docker compose --project-name "$SERVICE_NAME-$SLOT" --project-directory "$SLOT_DIR" --file "$SLOT_DIR/docker-compose.yml" up -d --no-deps --force-recreate app

RUNNING="$(docker inspect --format '{{.State.Running}}' "$CONTAINER_NAME")"
[[ "$RUNNING" == true ]] || { docker logs --tail 100 "$CONTAINER_NAME" >&2 || true; echo "Container is not running" >&2; exit 1; }
DEADLINE=$((SECONDS+120))
until curl --fail --silent --show-error "http://127.0.0.1:$HOST_PORT$HEALTH_PATH" >/dev/null; do
 if (( SECONDS>=DEADLINE )); then docker logs --tail 100 "$CONTAINER_NAME" >&2 || true; echo "Application readiness timed out for $SLOT" >&2; exit 1; fi
 sleep 3
done
# Application target groups are not attached to the ASG: only the dedicated
# active-production health group controls ASG ELB health. Register this slot
# explicitly after its application readiness check succeeds.
IMDS=http://169.254.169.254/latest
TOKEN="$(curl -fsS --connect-timeout 2 --max-time 5 -X PUT "$IMDS/api/token" -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
INSTANCE_ID="$(curl -fsS --connect-timeout 2 --max-time 5 -H "X-aws-ec2-metadata-token: $TOKEN" "$IMDS/meta-data/instance-id")"
if [[ "$SLOT" == blue ]]; then
  PUBLIC_TG="$(get_param public-blue-target-group-arn)"
  INTERNAL_TG="$(get_param internal-blue-target-group-arn)"
else
  PUBLIC_TG="$(get_param public-green-target-group-arn)"
  INTERNAL_TG="$(get_param internal-green-target-group-arn)"
fi
[[ "$INSTANCE_ID" =~ ^i-[a-f0-9]+$ ]] || { echo "Invalid EC2 instance ID from IMDS." >&2; exit 1; }
for arn in "$PUBLIC_TG" "$INTERNAL_TG"; do
  [[ "$arn" == arn:aws:elasticloadbalancing:*:targetgroup/* ]] || { echo "Invalid slot target group ARN." >&2; exit 1; }
  aws elbv2 register-targets --region "$AWS_REGION" --target-group-arn "$arn" --targets "Id=$INSTANCE_ID"
done

VERSION_TMP="$SLOT_DIR/.deployment-version.tmp.$"
printf '%s\n' "$VERSION" > "$VERSION_TMP"
chmod 0600 "$VERSION_TMP"
mv -f "$VERSION_TMP" "$SLOT_DIR/.deployment-version"

echo "Slot $SLOT is running, application readiness passed, and both slot target groups are registered."
docker ps --filter "name=^/$CONTAINER_NAME$" --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
