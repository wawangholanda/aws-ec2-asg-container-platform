#!/usr/bin/env bash
# Reconcile a newly booted EC2 instance to the atomic production deployment state.
set -Eeuo pipefail
umask 077

ENV_FILE="${ECP_RECONCILE_ENV_FILE:-/etc/ecp-reconcile.env}"
HEALTH_AGENT_ENV_FILE="${ECP_HEALTH_AGENT_ENV_FILE:-/etc/ecp-health-agent.env}"
HEALTH_AGENT_STATE_DIR="${ECP_HEALTH_AGENT_STATE_DIR:-/var/lib/ecp-health-agent}"
APP_ROOT="${ECP_APP_ROOT:-/opt}"
[[ -r "$ENV_FILE" ]] || { echo "Missing $ENV_FILE" >&2; exit 1; }
# shellcheck disable=SC1090
source "$ENV_FILE"
: "${SERVICE_NAME:?SERVICE_NAME is required}"
: "${SSM_PARAMETER_ROOT:=/ec2-container-platform/services/$SERVICE_NAME}"

for command in aws jq docker curl; do
  command -v "$command" >/dev/null 2>&1 || { echo "Missing required command: $command" >&2; exit 1; }
done
docker compose version >/dev/null 2>&1 || { echo "Docker Compose v2 is required." >&2; exit 1; }

IMDS=http://169.254.169.254/latest
TOKEN="$(curl -fsS --connect-timeout 2 --max-time 5 -X PUT "$IMDS/api/token" -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
imds() { curl -fsS --connect-timeout 2 --max-time 5 -H "X-aws-ec2-metadata-token: $TOKEN" "$IMDS/$1"; }
AWS_REGION="$(imds meta-data/placement/region)"
INSTANCE_ID="$(imds meta-data/instance-id)"
[[ "$AWS_REGION" =~ ^[a-z0-9-]+$ && "$INSTANCE_ID" =~ ^i-[a-f0-9]+$ ]] || { echo "Invalid EC2 metadata." >&2; exit 1; }
export AWS_REGION

get_parameter() {
  local name="$1" decrypt="${2:-false}"
  if [[ "$decrypt" == true ]]; then
    aws ssm get-parameter --region "$AWS_REGION" --name "$name" --with-decryption --query 'Parameter.Value' --output text
  else
    aws ssm get-parameter --region "$AWS_REGION" --name "$name" --query 'Parameter.Value' --output text
  fi
}

BLUE_PORT="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/blue-port")"
GREEN_PORT="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/green-port")"
CONTAINER_PORT="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/container-port")"
HEALTH_PATH="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/health-check-path")"
HEALTH_AGENT_PORT="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/health-agent-port")"
HEALTH_AGENT_PATH="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/health-agent-path")"
for port in "$BLUE_PORT" "$GREEN_PORT" "$CONTAINER_PORT" "$HEALTH_AGENT_PORT"; do
  if [[ ! "$port" =~ ^[0-9]+$ ]] || (( port <= 0 || port > 65535 )); then
    echo "Invalid runtime port in SSM." >&2
    exit 1
  fi
done
[[ "$BLUE_PORT" != "$GREEN_PORT" && "$HEALTH_PATH" == /* && "$HEALTH_AGENT_PATH" == /* ]] || { echo "Invalid runtime configuration." >&2; exit 1; }
PUBLIC_BLUE="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/public-blue-target-group-arn")"
PUBLIC_GREEN="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/public-green-target-group-arn")"
INTERNAL_BLUE="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/internal-blue-target-group-arn")"
INTERNAL_GREEN="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/internal-green-target-group-arn")"
for arn in "$PUBLIC_BLUE" "$PUBLIC_GREEN" "$INTERNAL_BLUE" "$INTERNAL_GREEN"; do
  [[ "$arn" == arn:aws:elasticloadbalancing:*:targetgroup/* ]] || { echo "Invalid application target group ARN in SSM." >&2; exit 1; }
  aws elbv2 register-targets --region "$AWS_REGION" --target-group-arn "$arn" --targets "Id=$INSTANCE_ID"
done

STATE="$(get_parameter "$SSM_PARAMETER_ROOT/deployment/state")"
if ! jq -e '
  .schema_version == 1
  and (.active_slot == "blue" or .active_slot == "green")
  and (.image_ref | type == "string")
  and (.version | type == "string" and length > 0)
' <<<"$STATE" >/dev/null; then
  echo "Atomic production deployment state is missing or invalid." >&2
  exit 1
fi
IMAGE_REF="$(jq -r '.image_ref' <<<"$STATE")"
if [[ -z "$IMAGE_REF" ]]; then
  echo "Application target groups registered; waiting for the first production deployment."
  exit 0
fi
SLOT="$(jq -r '.active_slot' <<<"$STATE")"
VERSION="$(jq -r '.version' <<<"$STATE")"
if [[ "$SLOT" == blue ]]; then HOST_PORT="$BLUE_PORT"; else HOST_PORT="$GREEN_PORT"; fi
[[ "$IMAGE_REF" == */* && "$IMAGE_REF" =~ @sha256:[a-f0-9]{64}$ ]] || { echo "Production image reference must be a registry-qualified immutable sha256 digest." >&2; exit 1; }
REGISTRY="${IMAGE_REF%%/*}"
APP_DIR="$APP_ROOT/$SERVICE_NAME/$SLOT"
install -d -o root -g root -m 0700 "$APP_DIR"
ENV_TMP="$APP_DIR/.env.tmp.$$"
DOCKER_CONFIG="$(mktemp -d)"
export DOCKER_CONFIG
cleanup_boot_files() {
  if [[ -n "${DOCKER_CONFIG:-}" ]]; then
    docker logout "$REGISTRY" >/dev/null 2>&1 || true
    rm -rf "$DOCKER_CONFIG"
  fi
  rm -f "${ENV_TMP:-}" "${COMPOSE_TMP:-}" "${VERSION_TMP:-}" "${HEALTH_ENV_TMP:-}" "${MARKER_TMP:-}"
}
trap cleanup_boot_files EXIT

REGISTRY_AUTH="$(get_parameter "$SSM_PARAMETER_ROOT/runtime/registry-auth" true)"
REGISTRY_USER="$(jq -er '.username | select(type == "string" and length > 0)' <<<"$REGISTRY_AUTH")"
REGISTRY_PASSWORD="$(jq -er '.password | select(type == "string" and length > 0)' <<<"$REGISTRY_AUTH")"
printf '%s' "$REGISTRY_PASSWORD" | docker login "$REGISTRY" --username "$REGISTRY_USER" --password-stdin >/dev/null
unset REGISTRY_PASSWORD REGISTRY_AUTH
get_parameter "$SSM_PARAMETER_ROOT/production/app/env" true > "$ENV_TMP"
[[ -s "$ENV_TMP" ]] || { echo "Production environment parameter is empty." >&2; exit 1; }
chmod 0600 "$ENV_TMP"
mv -f "$ENV_TMP" "$APP_DIR/.env"

CONTAINER="$SERVICE_NAME-$SLOT"
COMPOSE_FILE="$APP_DIR/docker-compose.yml"
COMPOSE_TMP="$COMPOSE_FILE.tmp.$$"
cat > "$COMPOSE_TMP" <<'COMPOSE'
services:
  app:
    image: ${DOCKER_IMAGE}
    container_name: ${CONTAINER_NAME}
    ports:
      - "${HOST_PORT}:${CONTAINER_PORT}"
    env_file:
      - .env
    restart: unless-stopped
    dns: [8.8.8.8, 1.1.1.1]
    logging:
      driver: json-file
      options:
        max-size: "10m"
        max-file: "3"
COMPOSE
chmod 0600 "$COMPOSE_TMP"
mv -f "$COMPOSE_TMP" "$COMPOSE_FILE"
export DOCKER_IMAGE="$IMAGE_REF" CONTAINER_NAME="$CONTAINER" HOST_PORT CONTAINER_PORT
CURRENT_IMAGE="$(docker inspect --format '{{.Config.Image}}' "$CONTAINER" 2>/dev/null || true)"
CURRENT_RUNNING="$(docker inspect --format '{{.State.Running}}' "$CONTAINER" 2>/dev/null || true)"
CURRENT_VERSION="$(cat "$APP_DIR/.deployment-version" 2>/dev/null || true)"
if [[ "$CURRENT_IMAGE" != "$IMAGE_REF" || "$CURRENT_RUNNING" != true || "$CURRENT_VERSION" != "$VERSION" ]]; then
  docker compose --project-name "$SERVICE_NAME-$SLOT" --project-directory "$APP_DIR" --file "$COMPOSE_FILE" pull app
  docker compose --project-name "$SERVICE_NAME-$SLOT" --project-directory "$APP_DIR" --file "$COMPOSE_FILE" up -d --no-deps --force-recreate app
  docker logout "$REGISTRY" >/dev/null 2>&1 || true
  rm -rf "$DOCKER_CONFIG"
  unset DOCKER_CONFIG
  VERSION_TMP="$APP_DIR/.deployment-version.tmp.$$"
  printf '%s\n' "$VERSION" > "$VERSION_TMP"
  chmod 0600 "$VERSION_TMP"
  mv -f "$VERSION_TMP" "$APP_DIR/.deployment-version"
fi

DEADLINE=$((SECONDS + 180))
until curl --fail --silent --show-error --max-time 3 "http://127.0.0.1:$HOST_PORT$HEALTH_PATH" >/dev/null; do
  if (( SECONDS >= DEADLINE )); then
    docker logs --tail 100 "$CONTAINER" >&2 || true
    echo "Production application readiness timed out." >&2
    exit 1
  fi
  sleep 3
done

# The ASG attaches only the dedicated health target group. Register the four
# application groups explicitly so passive Blue/Green slots do not affect ASG health.
ACTIVE_PUBLIC="$PUBLIC_BLUE"; ACTIVE_INTERNAL="$INTERNAL_BLUE"
if [[ "$SLOT" == green ]]; then ACTIVE_PUBLIC="$PUBLIC_GREEN"; ACTIVE_INTERNAL="$INTERNAL_GREEN"; fi
wait_target_healthy() {
  local arn="$1" deadline=$((SECONDS + 180)) state
  while (( SECONDS < deadline )); do
    state="$(aws elbv2 describe-target-health --region "$AWS_REGION" --target-group-arn "$arn" --targets "Id=$INSTANCE_ID" --query 'TargetHealthDescriptions[0].TargetHealth.State' --output text)"
    [[ "$state" == healthy ]] && return 0
    sleep 5
  done
  echo "Instance did not become healthy in target group $arn (last state: ${state:-unknown})." >&2
  return 1
}
wait_target_healthy "$ACTIVE_PUBLIC"
wait_target_healthy "$ACTIVE_INTERNAL"

HEALTH_ENV_TMP="$HEALTH_AGENT_ENV_FILE.tmp.$$"
cat > "$HEALTH_ENV_TMP" <<EOF
ECP_HEALTH_AGENT_LISTEN_HOST=0.0.0.0
ECP_HEALTH_AGENT_LISTEN_PORT=$HEALTH_AGENT_PORT
ECP_HEALTH_AGENT_BLUE_PORT=$BLUE_PORT
ECP_HEALTH_AGENT_GREEN_PORT=$GREEN_PORT
ECP_HEALTH_AGENT_APP_HEALTH_PATH=$HEALTH_PATH
ECP_HEALTH_AGENT_PATH=$HEALTH_AGENT_PATH
ECP_HEALTH_AGENT_STATE_FILE=$HEALTH_AGENT_STATE_DIR/active-slot
ECP_HEALTH_AGENT_TIMEOUT_SECONDS=2
EOF
chmod 0640 "$HEALTH_ENV_TMP"
chown root:ecp-health "$HEALTH_ENV_TMP"
mv -f "$HEALTH_ENV_TMP" "$HEALTH_AGENT_ENV_FILE"

install -d -o root -g ecp-health -m 0750 "$HEALTH_AGENT_STATE_DIR"
MARKER_TMP="$HEALTH_AGENT_STATE_DIR/active-slot.tmp.$$"
printf '%s\n' "$SLOT" > "$MARKER_TMP"
chown root:ecp-health "$MARKER_TMP"
chmod 0640 "$MARKER_TMP"
mv -f "$MARKER_TMP" "$HEALTH_AGENT_STATE_DIR/active-slot"
systemctl restart ecp-health-agent.service

DEADLINE=$((SECONDS + 30))
until curl --fail --silent --show-error --max-time 3 "http://127.0.0.1:${HEALTH_AGENT_PORT}${HEALTH_AGENT_PATH}" >/dev/null; do
  if (( SECONDS >= DEADLINE )); then
    echo "Health Agent did not become ready after application reconciliation." >&2
    exit 1
  fi
  sleep 2
done

echo "Reconciled $SERVICE_NAME to $VERSION ($IMAGE_REF), active slot=$SLOT, instance=$INSTANCE_ID."
