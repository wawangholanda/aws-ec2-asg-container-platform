#!/usr/bin/env bash
# Synchronize the Health Agent runtime contract and active-slot marker on an EC2 instance.
set -Eeuo pipefail
umask 077

SLOT="${1:?Usage: ssm-health-agent-remote.sh SLOT AWS_REGION SERVICE_NAME RUNTIME_PATH}"
AWS_REGION="${2:?AWS_REGION is required}"
SERVICE_NAME="${3:?SERVICE_NAME is required}"
RUNTIME_PATH="${4:?RUNTIME_PATH is required}"
case "$SLOT" in blue|green) ;; *) echo "Invalid active slot: $SLOT" >&2; exit 2 ;; esac
[[ "$SERVICE_NAME" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "Invalid service name." >&2; exit 2; }
[[ "$RUNTIME_PATH" == "/ec2-container-platform/services/$SERVICE_NAME/runtime" ]] || { echo "Unexpected runtime parameter path." >&2; exit 2; }

get_param() {
  aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/$1" --query Parameter.Value --output text
}
BLUE_PORT="$(get_param blue-port)"
GREEN_PORT="$(get_param green-port)"
HEALTH_PATH="$(get_param health-check-path)"
HEALTH_AGENT_PORT="$(get_param health-agent-port)"
HEALTH_AGENT_PATH="$(get_param health-agent-path)"
for port in "$BLUE_PORT" "$GREEN_PORT" "$HEALTH_AGENT_PORT"; do
  if [[ ! "$port" =~ ^[0-9]+$ ]] || (( port < 1 || port > 65535 )); then
    echo "Invalid runtime port in SSM." >&2
    exit 1
  fi
done
[[ "$BLUE_PORT" != "$GREEN_PORT" && "$HEALTH_PATH" == /* && "$HEALTH_AGENT_PATH" == /* ]] || {
  echo "Invalid Health Agent runtime configuration." >&2
  exit 1
}

install -d -o root -g ecp-health -m 0750 /var/lib/ecp-health-agent
ENV_TMP="/etc/ecp-health-agent.env.tmp.$$"
MARKER_TMP="/var/lib/ecp-health-agent/active-slot.tmp.$$"
trap 'rm -f "$ENV_TMP" "$MARKER_TMP"' EXIT

cat > "$ENV_TMP" <<EOF
ECP_HEALTH_AGENT_LISTEN_HOST=0.0.0.0
ECP_HEALTH_AGENT_LISTEN_PORT=$HEALTH_AGENT_PORT
ECP_HEALTH_AGENT_BLUE_PORT=$BLUE_PORT
ECP_HEALTH_AGENT_GREEN_PORT=$GREEN_PORT
ECP_HEALTH_AGENT_APP_HEALTH_PATH=$HEALTH_PATH
ECP_HEALTH_AGENT_PATH=$HEALTH_AGENT_PATH
ECP_HEALTH_AGENT_STATE_FILE=/var/lib/ecp-health-agent/active-slot
ECP_HEALTH_AGENT_TIMEOUT_SECONDS=2
EOF
printf '%s\n' "$SLOT" > "$MARKER_TMP"
chown root:ecp-health "$ENV_TMP" "$MARKER_TMP"
chmod 0640 "$ENV_TMP" "$MARKER_TMP"
mv -f "$ENV_TMP" /etc/ecp-health-agent.env
mv -f "$MARKER_TMP" /var/lib/ecp-health-agent/active-slot
systemctl restart ecp-health-agent.service

DEADLINE=$((SECONDS + 30))
until curl --fail --silent --show-error --max-time 3 "http://127.0.0.1:${HEALTH_AGENT_PORT}${HEALTH_AGENT_PATH}" >/dev/null; do
  if (( SECONDS >= DEADLINE )); then
    echo "Health Agent did not become ready for active slot $SLOT." >&2
    exit 1
  fi
  sleep 2
done
echo "Health Agent is ready for active slot $SLOT."
