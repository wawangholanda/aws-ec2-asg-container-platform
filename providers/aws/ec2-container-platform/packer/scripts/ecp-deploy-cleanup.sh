#!/usr/bin/env bash
set -Eeuo pipefail
for command in aws curl jq docker; do command -v "$command" >/dev/null 2>&1 || { echo "$command is required." >&2; exit 1; }; done
docker info >/dev/null 2>&1 || { echo "Docker daemon is unavailable; refusing slot cleanup." >&2; exit 1; }
get_param() { aws ssm get-parameter --region "$AWS_REGION" --name "$RUNTIME_PATH/$1" --query Parameter.Value --output text; }
IMDS="http://169.254.169.254/latest"
TOKEN="$(curl -fsS --connect-timeout 2 --max-time 5 -X PUT "$IMDS/api/token" -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
INSTANCE_ID="$(curl -fsS --connect-timeout 2 --max-time 5 -H "X-aws-ec2-metadata-token: $TOKEN" "$IMDS/meta-data/instance-id")"
[[ "$INSTANCE_ID" =~ ^i-[a-f0-9]+$ ]] || { echo "Invalid EC2 instance ID from IMDS." >&2; exit 1; }
if [[ "$TARGET_SLOT" == blue ]]; then PUBLIC_TG="$(get_param public-blue-target-group-arn)"; INTERNAL_TG="$(get_param internal-blue-target-group-arn)"; else PUBLIC_TG="$(get_param public-green-target-group-arn)"; INTERNAL_TG="$(get_param internal-green-target-group-arn)"; fi
for arn in "$PUBLIC_TG" "$INTERNAL_TG"; do
  [[ "$arn" =~ ^arn:aws:elasticloadbalancing:${AWS_REGION}:[0-9]{12}:targetgroup/[A-Za-z0-9-]+/[A-Fa-f0-9]+$ ]] || { echo "Invalid slot target group ARN." >&2; exit 1; }
  TARGETS="$(aws elbv2 describe-target-health --region "$AWS_REGION" --target-group-arn "$arn" --output json)"
  REGISTERED="$(jq --arg id "$INSTANCE_ID" '[.TargetHealthDescriptions[] | select(.Target.Id == $id and .TargetHealth.State != "unused")] | length' <<<"$TARGETS")"
  (( REGISTERED == 0 )) || { echo "Refusing cleanup: instance $INSTANCE_ID is still registered in $arn." >&2; exit 1; }
done
CONTAINER_NAME="$SERVICE_NAME-$TARGET_SLOT"
SLOT_DIR="$APP_DIR/$TARGET_SLOT"
[[ "$SLOT_DIR" == "/opt/$SERVICE_NAME/blue" || "$SLOT_DIR" == "/opt/$SERVICE_NAME/green" ]] || { echo "Refusing cleanup outside the service slot directory." >&2; exit 1; }
docker rm -f "$CONTAINER_NAME" >/dev/null 2>&1 || true
if docker inspect "$CONTAINER_NAME" >/dev/null 2>&1; then echo "Container $CONTAINER_NAME still exists; refusing to remove slot files." >&2; exit 1; fi
rm -rf -- "$SLOT_DIR"
echo "Inactive slot $TARGET_SLOT was removed."
