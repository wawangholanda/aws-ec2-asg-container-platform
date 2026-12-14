#!/usr/bin/env bash
set -Eeuo pipefail

: "${AWS_REGION:?Set AWS_REGION}"
: "${SERVICE_NAME:?Set SERVICE_NAME}"
: "${TARGET_CPU_PERCENT:?Set TARGET_CPU_PERCENT}"
: "${ASG_INSTANCE_WARMUP_SECONDS:=300}"
: "${TARGET_TRACKING_DISABLE_SCALE_IN:=true}"
: "${ASG_SCALE_IN_DRAINING_READY:=false}"

if [[ ! "$SERVICE_NAME" =~ ^[a-zA-Z0-9_.-]+$ ]] || (( ${#SERVICE_NAME} > 100 )); then
  echo "ERROR: SERVICE_NAME must use safe characters and be at most 100 characters." >&2
  exit 1
fi
[[ "${TARGET_TRACKING_ACTION:-configure}" == "configure" || "${TARGET_TRACKING_ACTION:-configure}" == "disable" ]] || { echo "ERROR: TARGET_TRACKING_ACTION must be configure or disable." >&2; exit 1; }
[[ "$TARGET_CPU_PERCENT" =~ ^([1-9]|[1-9][0-9]|100)$ ]] || { echo "ERROR: TARGET_CPU_PERCENT must be an integer from 10 to 100." >&2; exit 1; }
(( TARGET_CPU_PERCENT % 10 == 0 )) || { echo "ERROR: TARGET_CPU_PERCENT must use 10-percent increments." >&2; exit 1; }
[[ "$ASG_INSTANCE_WARMUP_SECONDS" =~ ^[0-9]+$ ]] || { echo "ERROR: ASG_INSTANCE_WARMUP_SECONDS must be a non-negative integer." >&2; exit 1; }
[[ "$TARGET_TRACKING_DISABLE_SCALE_IN" == "true" || "$TARGET_TRACKING_DISABLE_SCALE_IN" == "false" ]] || { echo "ERROR: TARGET_TRACKING_DISABLE_SCALE_IN must be true or false." >&2; exit 1; }
if [[ "${TARGET_TRACKING_ACTION:-configure}" == "configure" && "$TARGET_TRACKING_DISABLE_SCALE_IN" == "false" && "$ASG_SCALE_IN_DRAINING_READY" != "true" ]]; then
  echo "ERROR: Refusing Target Tracking scale-in until ASG termination draining is implemented and validated. Keep TARGET_TRACKING_DISABLE_SCALE_IN=true or set ASG_SCALE_IN_DRAINING_READY=true after approval." >&2
  exit 1
fi

command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI is required." >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required." >&2; exit 1; }

SSM_PREFIX="/ec2-container-platform/services/$SERVICE_NAME/asg/identity"
ASG_NAME="$(aws ssm get-parameter --region "$AWS_REGION" --name "$SSM_PREFIX/auto_scaling_group_name" --query 'Parameter.Value' --output text)"
[[ -n "$ASG_NAME" && "$ASG_NAME" != "None" ]] || { echo "ERROR: ASG identity is missing from SSM." >&2; exit 1; }

ASG_JSON="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
ASG_COUNT="$(jq '.AutoScalingGroups | length' <<<"$ASG_JSON")"
[[ "$ASG_COUNT" == "1" ]] || { echo "ERROR: Expected exactly one ASG named $ASG_NAME." >&2; exit 1; }
ASG_MIN="$(jq -r '.AutoScalingGroups[0].MinSize' <<<"$ASG_JSON")"
ASG_DESIRED="$(jq -r '.AutoScalingGroups[0].DesiredCapacity' <<<"$ASG_JSON")"
ASG_MAX="$(jq -r '.AutoScalingGroups[0].MaxSize' <<<"$ASG_JSON")"
(( ASG_MIN <= ASG_DESIRED && ASG_DESIRED <= ASG_MAX )) || { echo "ERROR: ASG capacity invariant is invalid." >&2; exit 1; }

POLICY_NAME="${SERVICE_NAME}-cpu-target-tracking"
echo "ASG: $ASG_NAME"
echo "Current capacity: min=$ASG_MIN desired=$ASG_DESIRED max=$ASG_MAX"
echo "Target Tracking policy: $POLICY_NAME"

if [[ "${TARGET_TRACKING_ACTION:-configure}" == "disable" ]]; then
  aws autoscaling delete-policy --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --policy-name "$POLICY_NAME"
  echo "Deleted Target Tracking policy $POLICY_NAME (if it existed)."
  exit 0
fi

CONFIG_FILE="$(mktemp)"
trap 'rm -f "$CONFIG_FILE"' EXIT
jq -n --argjson target "$TARGET_CPU_PERCENT" --argjson warmup "$ASG_INSTANCE_WARMUP_SECONDS" --argjson disable_scale_in "$TARGET_TRACKING_DISABLE_SCALE_IN" '{PredefinedMetricSpecification:{PredefinedMetricType:"ASGAverageCPUUtilization"},TargetValue:$target,EstimatedInstanceWarmup:$warmup,DisableScaleIn:$disable_scale_in}' > "$CONFIG_FILE"

aws autoscaling put-scaling-policy --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --policy-name "$POLICY_NAME" --policy-type TargetTrackingScaling --target-tracking-configuration "file://$CONFIG_FILE" --output json | jq '{PolicyARN, Alarms, AutoScalingGroupName}'
echo "Configured $POLICY_NAME at ${TARGET_CPU_PERCENT}% average CPU."
