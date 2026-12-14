#!/usr/bin/env bash
set -Eeuo pipefail
umask 077
CONFIG_FILE="/etc/ecp-deploy.env"
[[ -r "$CONFIG_FILE" ]] || { echo "Missing protected deployment configuration." >&2; exit 1; }
# shellcheck disable=SC1090
source "$CONFIG_FILE"
: "${AWS_REGION:?AWS_REGION is missing from the AMI configuration}"
: "${SERVICE_NAME:?SERVICE_NAME is missing from the AMI configuration}"
[[ "$SERVICE_NAME" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "Invalid configured service name." >&2; exit 2; }
ENVIRONMENT="${SSM_Environment:-}"
OPERATION="${SSM_Operation:-}"
IMAGE_URI="${SSM_ImageUri:-}"
VERSION="${SSM_Version:-}"
TARGET_SLOT="${SSM_TargetSlot:-}"
case "$ENVIRONMENT" in staging|production) ;; *) echo "Invalid SSM Environment." >&2; exit 2 ;; esac
case "$OPERATION" in deploy|migrate|health-sync|cleanup) ;; *) echo "Invalid SSM Operation." >&2; exit 2 ;; esac
case "$TARGET_SLOT" in blue|green) ;; *) echo "Invalid SSM TargetSlot." >&2; exit 2 ;; esac
[[ "$VERSION" =~ ^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$ ]] || { echo "Invalid SSM Version." >&2; exit 2; }
ROOT="/ec2-container-platform/services/$SERVICE_NAME"
RUNTIME_PATH="$ROOT/runtime"
STATE_PARAM="$ROOT/deployment/state"
APP_DIR="/opt/$SERVICE_NAME"
ENV_PARAMETER_NAME="$ROOT/$ENVIRONMENT/app/env"
for command in aws jq; do command -v "$command" >/dev/null 2>&1 || { echo "$command is required." >&2; exit 1; }; done
IMAGE_REPOSITORY="$(aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/image-repository" --query Parameter.Value --output text)"
[[ "$IMAGE_REPOSITORY" =~ ^[A-Za-z0-9.-]+(:[0-9]{1,5})?/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || { echo "The configured image repository is invalid." >&2; exit 1; }
IMAGE_DIGEST="${IMAGE_URI#"$IMAGE_REPOSITORY@sha256:"}"
[[ "$IMAGE_DIGEST" =~ ^[a-f0-9]{64}$ && "$IMAGE_URI" == "$IMAGE_REPOSITORY@sha256:$IMAGE_DIGEST" ]] || { echo "ImageUri must be exactly one SHA-256 digest in the configured service repository." >&2; exit 2; }
STATE_JSON="$(aws ssm get-parameter --region "$AWS_REGION" --name "$STATE_PARAM" --query Parameter.Value --output text)"
jq -e '.schema_version == 1 and (.active_slot == "blue" or .active_slot == "green") and (.image_ref | type == "string") and (.version | type == "string" and length > 0)' <<<"$STATE_JSON" >/dev/null || { echo "Invalid deployment state parameter." >&2; exit 1; }
ACTIVE_SLOT="$(jq -er '.active_slot' <<<"$STATE_JSON")"
export AWS_REGION SERVICE_NAME ENVIRONMENT OPERATION IMAGE_URI VERSION TARGET_SLOT ROOT RUNTIME_PATH STATE_PARAM APP_DIR ENV_PARAMETER_NAME IMAGE_REPOSITORY ACTIVE_SLOT
case "$OPERATION" in
  deploy|migrate)
    [[ "$TARGET_SLOT" != "$ACTIVE_SLOT" ]] || { echo "Refusing to deploy or migrate the currently active production slot." >&2; exit 1; }
    exec /usr/local/lib/ecp-deploy/application.sh
    ;;
  health-sync)
    [[ "$ENVIRONMENT" == production && "$TARGET_SLOT" == "$ACTIVE_SLOT" ]] || { echo "Health Agent synchronization is allowed only for the active production slot." >&2; exit 1; }
    exec /usr/local/lib/ecp-deploy/health-sync.sh
    ;;
  cleanup)
    [[ "$ENVIRONMENT" == production && "$TARGET_SLOT" != "$ACTIVE_SLOT" ]] || { echo "Cleanup is allowed only for an inactive production slot." >&2; exit 1; }
    exec /usr/local/lib/ecp-deploy/cleanup.sh
    ;;
esac
