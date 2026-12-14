#!/usr/bin/env bash
set -Eeuo pipefail

: "${AWS_REGION:?Set AWS_REGION}"
: "${SERVICE_NAME:?Set SERVICE_NAME}"
: "${SCHEDULE_ACTION:?Set SCHEDULE_ACTION}"
: "${SCHEDULE_NAME:?Set SCHEDULE_NAME}"

if [[ ! "$SERVICE_NAME" =~ ^[a-zA-Z0-9_.-]+$ ]] || (( ${#SERVICE_NAME} > 100 )); then
  echo "ERROR: SERVICE_NAME must use safe characters and be at most 100 characters." >&2
  exit 1
fi
if [[ ! "$SCHEDULE_NAME" =~ ^[a-zA-Z0-9_.-]+$ ]] || (( ${#SCHEDULE_NAME} > 64 )); then
  echo "ERROR: SCHEDULE_NAME must use letters, numbers, dot, underscore, or hyphen (max 64 characters)." >&2
  exit 1
fi
[[ "$SCHEDULE_ACTION" == "create" || "$SCHEDULE_ACTION" == "update" || "$SCHEDULE_ACTION" == "delete" ]] || { echo "ERROR: SCHEDULE_ACTION must be create, update, or delete." >&2; exit 1; }
: "${ASG_SCALE_IN_DRAINING_READY:=false}"

command -v aws >/dev/null 2>&1 || { echo "ERROR: AWS CLI is required." >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required." >&2; exit 1; }

SSM_PREFIX="/ec2-container-platform/services/$SERVICE_NAME/asg/identity"
ASG_NAME="$(aws ssm get-parameter --region "$AWS_REGION" --name "$SSM_PREFIX/auto_scaling_group_name" --query 'Parameter.Value' --output text)"
[[ -n "$ASG_NAME" && "$ASG_NAME" != "None" ]] || { echo "ERROR: ASG identity is missing from SSM." >&2; exit 1; }

ASG_JSON="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
[[ "$(jq '.AutoScalingGroups | length' <<<"$ASG_JSON")" == "1" ]] || { echo "ERROR: Expected exactly one ASG named $ASG_NAME." >&2; exit 1; }
ASG_MIN="$(jq -r '.AutoScalingGroups[0].MinSize' <<<"$ASG_JSON")"
ASG_DESIRED="$(jq -r '.AutoScalingGroups[0].DesiredCapacity' <<<"$ASG_JSON")"
ASG_MAX="$(jq -r '.AutoScalingGroups[0].MaxSize' <<<"$ASG_JSON")"
(( ASG_MIN <= ASG_DESIRED && ASG_DESIRED <= ASG_MAX )) || { echo "ERROR: Current ASG capacity invariant is invalid." >&2; exit 1; }

echo "ASG: $ASG_NAME"
echo "Current capacity: min=$ASG_MIN desired=$ASG_DESIRED max=$ASG_MAX"
echo "Scheduled action: $SCHEDULE_NAME"

EXISTING_COUNT="$(aws autoscaling describe-scheduled-actions --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --scheduled-action-names "$SCHEDULE_NAME" --query 'ScheduledUpdateGroupActions | length(@)' --output text)"

if [[ "$SCHEDULE_ACTION" == "create" && "$EXISTING_COUNT" != "0" ]]; then
  echo "ERROR: Scheduled action '$SCHEDULE_NAME' already exists. Use update_scheduled_scaling instead." >&2
  exit 1
fi
if [[ "$SCHEDULE_ACTION" == "update" && "$EXISTING_COUNT" == "0" ]]; then
  echo "ERROR: Scheduled action '$SCHEDULE_NAME' does not exist. Use create_scheduled_scaling first." >&2
  exit 1
fi

if [[ "$SCHEDULE_ACTION" == "delete" ]]; then
  if [[ "$EXISTING_COUNT" == "0" ]]; then
    echo "Scheduled action '$SCHEDULE_NAME' does not exist; nothing to delete."
  else
    aws autoscaling delete-scheduled-action --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --scheduled-action-name "$SCHEDULE_NAME"
    echo "Deleted scheduled action '$SCHEDULE_NAME'."
  fi
  aws autoscaling describe-scheduled-actions --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --output table
  exit 0
fi

if [[ "$ASG_SCALE_IN_DRAINING_READY" != "true" ]]; then
  echo "ERROR: Refusing to create/update scheduled capacity actions until ASG termination draining is implemented and validated. Set ASG_SCALE_IN_DRAINING_READY=true only after the lifecycle drain integration is approved." >&2
  exit 1
fi

: "${SCHEDULE_RECURRENCE:?Set SCHEDULE_RECURRENCE as a five-field cron expression}"
: "${SCHEDULE_TIME_ZONE:=Asia/Jakarta}"
: "${SCHEDULE_MIN_CAPACITY:?Set SCHEDULE_MIN_CAPACITY}"
: "${SCHEDULE_DESIRED_CAPACITY:?Set SCHEDULE_DESIRED_CAPACITY}"


# AWS Auto Scaling scheduled recurrence uses five cron fields: minute hour day-of-month month day-of-week.
read -r -a CRON_FIELDS <<<"$SCHEDULE_RECURRENCE"
(( ${#CRON_FIELDS[@]} == 5 )) || { echo "ERROR: SCHEDULE_RECURRENCE must contain exactly five cron fields (minute hour day-of-month month day-of-week)." >&2; exit 1; }
for value in "$SCHEDULE_MIN_CAPACITY" "$SCHEDULE_DESIRED_CAPACITY"; do
  [[ "$value" =~ ^[0-9]+$ ]] || { echo "ERROR: Scheduled capacities must be non-negative integers." >&2; exit 1; }
done
(( SCHEDULE_MIN_CAPACITY <= SCHEDULE_DESIRED_CAPACITY && SCHEDULE_DESIRED_CAPACITY <= ASG_MAX )) || {
  echo "ERROR: Require min capacity <= desired capacity <= Terraform-managed ASG max_size ($ASG_MAX)." >&2
  exit 1
}
[[ "$SCHEDULE_TIME_ZONE" =~ ^[A-Za-z0-9_+./-]+$ ]] || { echo "ERROR: SCHEDULE_TIME_ZONE must be a valid-looking IANA timezone name, such as Asia/Jakarta." >&2; exit 1; }

echo "Requested recurrence: $SCHEDULE_RECURRENCE ($SCHEDULE_TIME_ZONE)"
echo "Requested capacity: min=$SCHEDULE_MIN_CAPACITY desired=$SCHEDULE_DESIRED_CAPACITY"
echo "Terraform-managed hard max_size (unchanged): $ASG_MAX"

aws autoscaling put-scheduled-update-group-action \
  --region "$AWS_REGION" \
  --auto-scaling-group-name "$ASG_NAME" \
  --scheduled-action-name "$SCHEDULE_NAME" \
  --recurrence "$SCHEDULE_RECURRENCE" \
  --time-zone "$SCHEDULE_TIME_ZONE" \
  --min-size "$SCHEDULE_MIN_CAPACITY" \
  --desired-capacity "$SCHEDULE_DESIRED_CAPACITY"

echo "Successfully $SCHEDULE_ACTION scheduled action '$SCHEDULE_NAME'."
aws autoscaling describe-scheduled-actions --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --scheduled-action-names "$SCHEDULE_NAME" --output table
