#!/usr/bin/env bash
set -Eeuo pipefail

: "${AWS_REGION:?Set AWS_REGION}"
: "${SERVICE_NAME:?Set SERVICE_NAME}"
: "${VALIDATED_AMI_ID:?Missing VALIDATED_AMI_ID artifact from create_ami_validate}"
: "${ASG_INSTANCE_WARMUP_SECONDS:=300}"
: "${ASG_MIN_HEALTHY_PERCENTAGE:=100}"
: "${ASG_MAX_HEALTHY_PERCENTAGE:=110}"
: "${ASG_REFRESH_TIMEOUT_SECONDS:=7200}"
: "${ASG_REFRESH_POLL_SECONDS:=30}"
: "${ASG_BOOTSTRAP_RECONCILIATION_READY:=false}"

[[ "$ASG_BOOTSTRAP_RECONCILIATION_READY" == "true" || "$ASG_BOOTSTRAP_RECONCILIATION_READY" == "false" ]] || {
  echo "ERROR: ASG_BOOTSTRAP_RECONCILIATION_READY must be true or false." >&2
  exit 1
}
[[ "$ASG_BOOTSTRAP_RECONCILIATION_READY" == "true" ]] || {
  echo "ERROR: Refusing Instance Refresh: new EC2 instances must have tested boot-time deployment reconciliation before they replace the current application fleet. Set ASG_BOOTSTRAP_RECONCILIATION_READY=true only after that integration is deployed and verified." >&2
  exit 1
}

[[ "$VALIDATED_AMI_ID" =~ ^ami-[a-f0-9]+$ ]] || { echo "ERROR: Invalid AMI ID: $VALIDATED_AMI_ID" >&2; exit 1; }
[[ "$SERVICE_NAME" =~ ^[a-zA-Z0-9_.-]+$ ]] || { echo "ERROR: Invalid SERVICE_NAME." >&2; exit 1; }
[[ "$ASG_INSTANCE_WARMUP_SECONDS" =~ ^[0-9]+$ ]] || { echo "ERROR: ASG_INSTANCE_WARMUP_SECONDS must be an integer." >&2; exit 1; }
[[ "$ASG_REFRESH_TIMEOUT_SECONDS" =~ ^[0-9]+$ ]] || { echo "ERROR: ASG_REFRESH_TIMEOUT_SECONDS must be an integer." >&2; exit 1; }
[[ "$ASG_REFRESH_POLL_SECONDS" =~ ^[1-9][0-9]*$ ]] || { echo "ERROR: ASG_REFRESH_POLL_SECONDS must be a positive integer." >&2; exit 1; }
if [[ ! "$ASG_MIN_HEALTHY_PERCENTAGE" =~ ^[0-9]+$ ]] || (( ASG_MIN_HEALTHY_PERCENTAGE > 100 )); then
  echo "ERROR: ASG_MIN_HEALTHY_PERCENTAGE must be 0..100." >&2
  exit 1
fi
if [[ ! "$ASG_MAX_HEALTHY_PERCENTAGE" =~ ^[0-9]+$ ]] || (( ASG_MAX_HEALTHY_PERCENTAGE < 100 || ASG_MAX_HEALTHY_PERCENTAGE > 200 )); then
  echo "ERROR: ASG_MAX_HEALTHY_PERCENTAGE must be 100..200." >&2
  exit 1
fi
(( ASG_MAX_HEALTHY_PERCENTAGE >= ASG_MIN_HEALTHY_PERCENTAGE )) || { echo "ERROR: max healthy percentage must be >= min healthy percentage." >&2; exit 1; }
(( ASG_MAX_HEALTHY_PERCENTAGE - ASG_MIN_HEALTHY_PERCENTAGE <= 100 )) || { echo "ERROR: healthy percentage range cannot exceed 100." >&2; exit 1; }

PARAMETER_PREFIX="/ec2-container-platform/services/${SERVICE_NAME}/asg"
get_parameter() {
  aws ssm get-parameter --region "$AWS_REGION" --name "$1" --query 'Parameter.Value' --output text
}
put_parameter() {
  aws ssm put-parameter --region "$AWS_REGION" --name "$1" --type String --value "$2" --overwrite >/dev/null
}

ASG_NAME="$(get_parameter "$PARAMETER_PREFIX/identity/auto_scaling_group_name")"
SSM_LT_ID="$(get_parameter "$PARAMETER_PREFIX/identity/launch_template_id")"
[[ -n "$ASG_NAME" && "$ASG_NAME" != None ]] || { echo "ERROR: ASG name parameter is empty." >&2; exit 1; }
[[ "$SSM_LT_ID" =~ ^lt-[a-f0-9]+$ ]] || { echo "ERROR: Invalid Launch Template ID in SSM: $SSM_LT_ID" >&2; exit 1; }

ASG_JSON="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
ASG_COUNT="$(jq '.AutoScalingGroups | length' <<<"$ASG_JSON")"
[[ "$ASG_COUNT" == "1" ]] || { echo "ERROR: ASG $ASG_NAME was not found uniquely." >&2; exit 1; }
ASG_LT_ID="$(jq -r '.AutoScalingGroups[0].LaunchTemplate.LaunchTemplateId // empty' <<<"$ASG_JSON")"
SOURCE_VERSION="$(jq -r '.AutoScalingGroups[0].LaunchTemplate.Version // empty' <<<"$ASG_JSON")"
DESIRED_CAPACITY="$(jq -r '.AutoScalingGroups[0].DesiredCapacity' <<<"$ASG_JSON")"
MAX_SIZE="$(jq -r '.AutoScalingGroups[0].MaxSize' <<<"$ASG_JSON")"
HEALTH_CHECK_TYPE="$(jq -r '.AutoScalingGroups[0].HealthCheckType // "EC2"' <<<"$ASG_JSON")"
STATE_PARAM="/ec2-container-platform/services/$SERVICE_NAME/deployment/state"
STATE_JSON="$(get_parameter "$STATE_PARAM")"
jq -e '
  .schema_version == 1
  and (.active_slot == "blue" or .active_slot == "green")
  and (.image_ref | type == "string" and test("@sha256:[a-f0-9]{64}$"))
  and (.version | type == "string" and length > 0)
' <<<"$STATE_JSON" >/dev/null || {
  echo "ERROR: Refusing ASG refresh without a valid production deployment state and immutable image digest." >&2
  exit 1
}

HEALTH_TG_ARN="$(get_parameter "/ec2-container-platform/services/$SERVICE_NAME/runtime/health-target-group-arn")"
ATTACHED_TGS="$(jq -c '.AutoScalingGroups[0].TargetGroupARNs // []' <<<"$ASG_JSON")"
jq -e --arg arn "$HEALTH_TG_ARN" 'length == 1 and .[0] == $arn' <<<"$ATTACHED_TGS" >/dev/null || {
  echo "ERROR: ASG must attach only the dedicated Health Target Group before Instance Refresh." >&2
  exit 1
}
ASG_INSTANCE_IDS="$(jq -r '.AutoScalingGroups[0].Instances[]? | select(.LifecycleState == "InService") | .InstanceId' <<<"$ASG_JSON" | sort)"
[[ -n "$ASG_INSTANCE_IDS" ]] || { echo "ERROR: ASG has no InService instances to validate." >&2; exit 1; }
HEALTH_DATA="$(aws elbv2 describe-target-health --region "$AWS_REGION" --target-group-arn "$HEALTH_TG_ARN" --output json)"
HEALTHY_IDS="$(jq -r '.TargetHealthDescriptions[]? | select(.TargetHealth.State == "healthy") | .Target.Id' <<<"$HEALTH_DATA" | sort)"
MISSING_HEALTH="$(comm -23 <(printf '%s\n' "$ASG_INSTANCE_IDS") <(printf '%s\n' "$HEALTHY_IDS"))"
[[ -z "$MISSING_HEALTH" ]] || {
  echo "ERROR: Dedicated Health Target Group is not healthy for every InService ASG instance: $MISSING_HEALTH" >&2
  exit 1
}

if [[ "$HEALTH_CHECK_TYPE" != "ELB" ]]; then
  echo "Enabling ELB health checks; all InService instances are healthy in the dedicated active-production Health Target Group."
  aws autoscaling update-auto-scaling-group --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --health-check-type ELB
  ASG_JSON="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
  HEALTH_CHECK_TYPE="$(jq -r '.AutoScalingGroups[0].HealthCheckType // "EC2"' <<<"$ASG_JSON")"
  [[ "$HEALTH_CHECK_TYPE" == "ELB" ]] || { echo "ERROR: ASG did not accept ELB health-check mode." >&2; exit 1; }
fi
[[ "$ASG_LT_ID" == "$SSM_LT_ID" ]] || {
  echo "ERROR: ASG Launch Template ID ($ASG_LT_ID) differs from Terraform-published SSM ID ($SSM_LT_ID). Refusing to update." >&2
  exit 1
}
[[ "$SOURCE_VERSION" =~ ^[0-9]+$ ]] || { echo "ERROR: ASG must use a pinned numeric Launch Template version; got '$SOURCE_VERSION'." >&2; exit 1; }
(( DESIRED_CAPACITY > 0 )) || { echo "ERROR: ASG desired capacity must be greater than zero for an instance refresh." >&2; exit 1; }

SOURCE_LT_DATA="$(aws ec2 describe-launch-template-versions --region "$AWS_REGION" --launch-template-id "$ASG_LT_ID" --versions "$SOURCE_VERSION" --output json)"
ASG_INSTANCE_TYPE="$(jq -r '.LaunchTemplateVersions[0].LaunchTemplateData.InstanceType // empty' <<<"$SOURCE_LT_DATA")"
if [[ -z "$ASG_INSTANCE_TYPE" ]]; then
  ASG_INSTANCE_TYPE="$(get_parameter "$PARAMETER_PREFIX/launch_template/instance_type")"
fi
[[ -n "$ASG_INSTANCE_TYPE" && "$ASG_INSTANCE_TYPE" != None ]] || {
  echo "ERROR: Could not determine the ASG instance type from its Launch Template or SSM." >&2
  exit 1
}
AMI_INFO="$(aws ec2 describe-images --region "$AWS_REGION" --image-ids "$VALIDATED_AMI_ID" --output json)"
AMI_ARCH="$(jq -r '.Images[0].Architecture // empty' <<<"$AMI_INFO")"
[[ "$AMI_ARCH" == arm64 || "$AMI_ARCH" == x86_64 ]] || { echo "ERROR: AMI architecture is invalid or the AMI is not visible." >&2; exit 1; }
SUPPORTED_ARCH="$(aws ec2 describe-instance-types --region "$AWS_REGION" --instance-types "$ASG_INSTANCE_TYPE" --query 'InstanceTypes[0].ProcessorInfo.SupportedArchitectures' --output json)"
jq -e --arg arch "$AMI_ARCH" 'index($arch) != null' <<<"$SUPPORTED_ARCH" >/dev/null || {
  echo "ERROR: ASG instance type $ASG_INSTANCE_TYPE does not support AMI architecture $AMI_ARCH." >&2
  exit 1
}

SURGE_CAPACITY=$(( (DESIRED_CAPACITY * ASG_MAX_HEALTHY_PERCENTAGE + 99) / 100 ))
if (( SURGE_CAPACITY > MAX_SIZE )); then
  echo "ERROR: ASG max_size ($MAX_SIZE) cannot accommodate the refresh surge ($SURGE_CAPACITY) for desired capacity ($DESIRED_CAPACITY) at max healthy $ASG_MAX_HEALTHY_PERCENTAGE%. Increase Terraform-managed max_size first, then retry." >&2
  exit 1
fi

REFRESH_HISTORY="$(aws autoscaling describe-instance-refreshes --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --max-records 20 --output json)"
ACTIVE_REFRESH="$(jq -r '[.InstanceRefreshes[] | select(.Status == "Pending" or .Status == "InProgress" or .Status == "RollbackInProgress" or .Status == "Cancelling")][0].InstanceRefreshId // empty' <<<"$REFRESH_HISTORY")"
[[ -z "$ACTIVE_REFRESH" ]] || {
  echo "ERROR: ASG already has an active Instance Refresh: $ACTIVE_REFRESH" >&2
  exit 1
}

echo "ASG: $ASG_NAME"
echo "Launch Template: $ASG_LT_ID"
echo "Current version: $SOURCE_VERSION"
echo "Validated AMI: $VALIDATED_AMI_ID"
echo "Desired / max capacity: $DESIRED_CAPACITY / $MAX_SIZE"
echo "Creating a new immutable Launch Template version; only ImageId will change."

LT_RESULT="$(aws ec2 create-launch-template-version \
  --region "$AWS_REGION" \
  --launch-template-id "$ASG_LT_ID" \
  --source-version "$SOURCE_VERSION" \
  --version-description "AMI ${VALIDATED_AMI_ID} from ${CI_COMMIT_TAG:-manual}" \
  --launch-template-data "$(jq -nc --arg ami "$VALIDATED_AMI_ID" '{ImageId:$ami}')" \
  --output json)"
NEW_LT_VERSION="$(jq -r '.LaunchTemplateVersion.VersionNumber' <<<"$LT_RESULT")"
[[ "$NEW_LT_VERSION" =~ ^[0-9]+$ ]] || { echo "ERROR: Could not determine new Launch Template version." >&2; exit 1; }

aws autoscaling update-auto-scaling-group \
  --region "$AWS_REGION" \
  --auto-scaling-group-name "$ASG_NAME" \
  --launch-template "LaunchTemplateId=$ASG_LT_ID,Version=$NEW_LT_VERSION"

REFRESH_CONFIG="$(mktemp)"
trap 'rm -f "$REFRESH_CONFIG"' EXIT
jq -n \
  --arg name "$ASG_NAME" \
  --arg lt "$ASG_LT_ID" \
  --arg version "$NEW_LT_VERSION" \
  --argjson warmup "$ASG_INSTANCE_WARMUP_SECONDS" \
  --argjson minHealthy "$ASG_MIN_HEALTHY_PERCENTAGE" \
  --argjson maxHealthy "$ASG_MAX_HEALTHY_PERCENTAGE" \
  '{
    AutoScalingGroupName:$name,
    DesiredConfiguration:{LaunchTemplate:{LaunchTemplateId:$lt,Version:$version}},
    Preferences:{
      InstanceWarmup:$warmup,
      MinHealthyPercentage:$minHealthy,
      MaxHealthyPercentage:$maxHealthy,
      AutoRollback:true,
      SkipMatching:true,
      ScaleInProtectedInstances:"Wait",
      StandbyInstances:"Wait"
    }
  }' > "$REFRESH_CONFIG"

if ! REFRESH_ID="$(aws autoscaling start-instance-refresh --region "$AWS_REGION" --cli-input-json "file://$REFRESH_CONFIG" --query 'InstanceRefreshId' --output text)"; then
  echo "ERROR: Could not start Instance Refresh; restoring the ASG's previous Launch Template version." >&2
  aws autoscaling update-auto-scaling-group --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --launch-template "LaunchTemplateId=$ASG_LT_ID,Version=$SOURCE_VERSION"
  exit 1
fi
[[ -n "$REFRESH_ID" && "$REFRESH_ID" != None ]] || {
  echo "ERROR: AWS did not return an Instance Refresh ID; restoring the previous Launch Template version." >&2
  aws autoscaling update-auto-scaling-group --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --launch-template "LaunchTemplateId=$ASG_LT_ID,Version=$SOURCE_VERSION"
  exit 1
}
echo "Started Instance Refresh: $REFRESH_ID"

START_EPOCH="$(date +%s)"
TIMEOUT_ROLLBACK_REQUESTED=false
while true; do
  REFRESH_JSON="$(aws autoscaling describe-instance-refreshes --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --instance-refresh-ids "$REFRESH_ID" --output json)"
  STATUS="$(jq -r '.InstanceRefreshes[0].Status // "Unknown"' <<<"$REFRESH_JSON")"
  PERCENT="$(jq -r '.InstanceRefreshes[0].PercentageComplete // 0' <<<"$REFRESH_JSON")"
  REASON="$(jq -r '.InstanceRefreshes[0].StatusReason // empty' <<<"$REFRESH_JSON")"
  echo "Instance Refresh $REFRESH_ID: $STATUS ($PERCENT%) ${REASON:+- $REASON}"

  case "$STATUS" in
    Successful) break ;;
    Failed|Cancelled|RollbackFailed)
      echo "ERROR: Instance Refresh ended with status $STATUS. Inspect ASG scaling activities and instance health." >&2
      exit 1
      ;;
    RollbackSuccessful)
      echo "ERROR: AWS automatically rolled back the ASG to its previous configuration." >&2
      exit 1
      ;;
    Pending|InProgress|Cancelling|RollbackInProgress) ;;
    *)
      echo "ERROR: Unexpected Instance Refresh status: $STATUS" >&2
      exit 1
      ;;
  esac

  NOW="$(date +%s)"
  if (( NOW - START_EPOCH >= ASG_REFRESH_TIMEOUT_SECONDS )) && [[ "$TIMEOUT_ROLLBACK_REQUESTED" == false ]]; then
    echo "ERROR: Instance Refresh exceeded timeout (${ASG_REFRESH_TIMEOUT_SECONDS}s); requesting an explicit rollback." >&2
    aws autoscaling rollback-instance-refresh --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --instance-refresh-id "$REFRESH_ID"
    TIMEOUT_ROLLBACK_REQUESTED=true
    START_EPOCH="$(date +%s)"
  elif (( NOW - START_EPOCH >= ASG_REFRESH_TIMEOUT_SECONDS )) && [[ "$TIMEOUT_ROLLBACK_REQUESTED" == true ]]; then
    echo "ERROR: Instance Refresh rollback did not finish before the timeout. Manual AWS investigation is required." >&2
    exit 1
  fi
  sleep "$ASG_REFRESH_POLL_SECONDS"
done

FINAL_ASG_JSON="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
FINAL_VERSION="$(jq -r '.AutoScalingGroups[0].LaunchTemplate.Version // empty' <<<"$FINAL_ASG_JSON")"
[[ "$FINAL_VERSION" == "$NEW_LT_VERSION" ]] || {
  echo "ERROR: Instance Refresh succeeded but ASG now points to LT version '$FINAL_VERSION', expected '$NEW_LT_VERSION'. SSM metadata was not updated." >&2
  exit 1
}

put_parameter "$PARAMETER_PREFIX/launch_template/version" "$NEW_LT_VERSION"
put_parameter "$PARAMETER_PREFIX/launch_template/ami_id" "$VALIDATED_AMI_ID"
echo "SUCCESS: ASG is using Launch Template version $NEW_LT_VERSION with AMI $VALIDATED_AMI_ID."
