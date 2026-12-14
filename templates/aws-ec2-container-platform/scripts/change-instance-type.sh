#!/usr/bin/env bash
set -Eeuo pipefail

: "${AWS_REGION:?Set AWS_REGION}"
: "${SERVICE_NAME:?Set SERVICE_NAME}"
: "${TARGET_INSTANCE_TYPE:?Set TARGET_INSTANCE_TYPE}"
: "${ASG_INSTANCE_WARMUP_SECONDS:=300}"
: "${ASG_MIN_HEALTHY_PERCENTAGE:=100}"
: "${ASG_MAX_HEALTHY_PERCENTAGE:=110}"
: "${ASG_REFRESH_TIMEOUT_SECONDS:=7200}"
: "${ASG_REFRESH_POLL_SECONDS:=30}"
: "${ASG_BOOTSTRAP_RECONCILIATION_READY:=false}"

[[ "$ASG_BOOTSTRAP_RECONCILIATION_READY" == "true" ]] || {
  echo "ERROR: Refusing instance-type Instance Refresh until boot reconciliation and the dedicated ELB health gate are validated. Keep ASG_BOOTSTRAP_RECONCILIATION_READY=false until the authorized staging canary passes." >&2
  exit 1
}

[[ "$SERVICE_NAME" =~ ^[a-zA-Z0-9_.-]+$ ]] || { echo "ERROR: Invalid SERVICE_NAME." >&2; exit 1; }
[[ "$TARGET_INSTANCE_TYPE" =~ ^[a-z0-9][a-z0-9.-]*$ ]] || { echo "ERROR: Invalid TARGET_INSTANCE_TYPE." >&2; exit 1; }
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

PREFIX="/ec2-container-platform/services/${SERVICE_NAME}/asg"
get_parameter() { aws ssm get-parameter --region "$AWS_REGION" --name "$1" --query 'Parameter.Value' --output text; }
put_parameter() { aws ssm put-parameter --region "$AWS_REGION" --name "$1" --type String --value "$2" --overwrite >/dev/null; }

ASG_NAME="$(get_parameter "$PREFIX/identity/auto_scaling_group_name")"
SSM_LT_ID="$(get_parameter "$PREFIX/identity/launch_template_id")"
[[ -n "$ASG_NAME" && "$ASG_NAME" != None ]] || { echo "ERROR: ASG name parameter is empty." >&2; exit 1; }
[[ "$SSM_LT_ID" =~ ^lt-[a-f0-9]+$ ]] || { echo "ERROR: Invalid Launch Template ID in SSM." >&2; exit 1; }

ASG_JSON="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
[[ "$(jq '.AutoScalingGroups | length' <<<"$ASG_JSON")" == "1" ]] || { echo "ERROR: ASG was not found uniquely." >&2; exit 1; }
HEALTH_CHECK_TYPE="$(jq -r '.AutoScalingGroups[0].HealthCheckType // "EC2"' <<<"$ASG_JSON")"
[[ "$HEALTH_CHECK_TYPE" == "ELB" ]] || { echo "ERROR: ASG must already use ELB health checks before instance-type refresh." >&2; exit 1; }
HEALTH_TG_ARN="$(aws ssm get-parameter --region "$AWS_REGION" --name "/ec2-container-platform/services/$SERVICE_NAME/runtime/health-target-group-arn" --query 'Parameter.Value' --output text)"
jq -e --arg arn "$HEALTH_TG_ARN" '(.AutoScalingGroups[0].TargetGroupARNs // []) as $tgs | ($tgs | length) == 1 and $tgs[0] == $arn' <<<"$ASG_JSON" >/dev/null || {
  echo "ERROR: ASG must attach only the dedicated Health Target Group." >&2
  exit 1
}
IN_SERVICE_IDS="$(jq -r '.AutoScalingGroups[0].Instances[]? | select(.LifecycleState == "InService") | .InstanceId' <<<"$ASG_JSON" | sort)"
[[ -n "$IN_SERVICE_IDS" ]] || { echo "ERROR: ASG has no InService instances to validate." >&2; exit 1; }
HEALTH_DATA="$(aws elbv2 describe-target-health --region "$AWS_REGION" --target-group-arn "$HEALTH_TG_ARN" --output json)"
HEALTHY_IDS="$(jq -r '.TargetHealthDescriptions[]? | select(.TargetHealth.State == "healthy") | .Target.Id' <<<"$HEALTH_DATA" | sort)"
MISSING_HEALTH="$(comm -23 <(printf '%s\n' "$IN_SERVICE_IDS") <(printf '%s\n' "$HEALTHY_IDS"))"
[[ -z "$MISSING_HEALTH" ]] || { echo "ERROR: Dedicated Health Target Group is not healthy for every InService instance: $MISSING_HEALTH" >&2; exit 1; }
ASG_LT_ID="$(jq -r '.AutoScalingGroups[0].LaunchTemplate.LaunchTemplateId // empty' <<<"$ASG_JSON")"
SOURCE_VERSION="$(jq -r '.AutoScalingGroups[0].LaunchTemplate.Version // empty' <<<"$ASG_JSON")"
DESIRED="$(jq -r '.AutoScalingGroups[0].DesiredCapacity' <<<"$ASG_JSON")"
MIN_SIZE="$(jq -r '.AutoScalingGroups[0].MinSize' <<<"$ASG_JSON")"
MAX_SIZE="$(jq -r '.AutoScalingGroups[0].MaxSize' <<<"$ASG_JSON")"
[[ "$ASG_LT_ID" == "$SSM_LT_ID" ]] || { echo "ERROR: ASG Launch Template ID does not match SSM identity." >&2; exit 1; }
[[ "$SOURCE_VERSION" =~ ^[0-9]+$ ]] || { echo "ERROR: ASG must use a pinned numeric Launch Template version." >&2; exit 1; }
(( DESIRED >= MIN_SIZE && DESIRED <= MAX_SIZE && DESIRED > 0 )) || { echo "ERROR: ASG capacity invariant is invalid or desired capacity is zero." >&2; exit 1; }

ACTIVE="$(aws autoscaling describe-instance-refreshes --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --max-records 20 --output json)"
ACTIVE_ID="$(jq -r '[.InstanceRefreshes[] | select(.Status == "Pending" or .Status == "InProgress" or .Status == "RollbackInProgress" or .Status == "Cancelling")][0].InstanceRefreshId // empty' <<<"$ACTIVE")"
[[ -z "$ACTIVE_ID" ]] || { echo "ERROR: An Instance Refresh is already active: $ACTIVE_ID" >&2; exit 1; }

SOURCE_LT="$(aws ec2 describe-launch-template-versions --region "$AWS_REGION" --launch-template-id "$ASG_LT_ID" --versions "$SOURCE_VERSION" --output json)"
LT_DATA="$(jq -c '.LaunchTemplateVersions[0].LaunchTemplateData // empty' <<<"$SOURCE_LT")"
SOURCE_TYPE="$(jq -r '.InstanceType // empty' <<<"$LT_DATA")"
AMI_ID="$(jq -r '.ImageId // empty' <<<"$LT_DATA")"
[[ -n "$SOURCE_TYPE" && -n "$AMI_ID" ]] || { echo "ERROR: Active Launch Template must define InstanceType and ImageId." >&2; exit 1; }
if [[ "$SOURCE_TYPE" == "$TARGET_INSTANCE_TYPE" ]]; then
  echo "Instance type is already $TARGET_INSTANCE_TYPE; no change required."
  exit 0
fi

# This reusable platform depends on an instance role, explicit security groups,
# and IMDSv2. Refuse to mutate an LT that does not meet those baseline controls.
jq -e '(.IamInstanceProfile.Arn // .IamInstanceProfile.Name // "") != ""' <<<"$LT_DATA" >/dev/null || {
  echo "ERROR: Launch Template has no IAM instance profile; SSM/runtime access cannot be assumed." >&2; exit 1;
}
jq -e '((.SecurityGroupIds // []) | length > 0) or (([.NetworkInterfaces[]?.Groups[]?] | length) > 0)' <<<"$LT_DATA" >/dev/null || {
  echo "ERROR: Launch Template has no explicit security group." >&2; exit 1;
}
IMDS_TOKENS="$(jq -r '.MetadataOptions.HttpTokens // "optional"' <<<"$LT_DATA")"
[[ "$IMDS_TOKENS" == required ]] || {
  echo "ERROR: Launch Template must require IMDSv2 (MetadataOptions.HttpTokens=required)." >&2; exit 1;
}

AMI_ARCH="$(aws ec2 describe-images --region "$AWS_REGION" --image-ids "$AMI_ID" --query 'Images[0].Architecture' --output text)"
[[ "$AMI_ARCH" == arm64 || "$AMI_ARCH" == x86_64 ]] || { echo "ERROR: Could not determine active AMI architecture." >&2; exit 1; }

TARGET_INFO="$(aws ec2 describe-instance-types --region "$AWS_REGION" --instance-types "$TARGET_INSTANCE_TYPE" --output json)"
[[ "$(jq '.InstanceTypes | length' <<<"$TARGET_INFO")" == "1" ]] || { echo "ERROR: Target instance type is unavailable in $AWS_REGION." >&2; exit 1; }
jq -e --arg arch "$AMI_ARCH" '.InstanceTypes[0].ProcessorInfo.SupportedArchitectures | index($arch) != null' <<<"$TARGET_INFO" >/dev/null || {
  echo "ERROR: $TARGET_INSTANCE_TYPE does not support active AMI architecture $AMI_ARCH." >&2; exit 1;
}

# Validate Launch Template network interface count and optional EFA requirements.
LT_ENI_COUNT="$(jq 'if (.NetworkInterfaces // []) | length > 0 then (.NetworkInterfaces | length) else 1 end' <<<"$LT_DATA")"
MAX_ENI="$(jq -r '.InstanceTypes[0].NetworkInfo.MaximumNetworkInterfaces // 0' <<<"$TARGET_INFO")"
(( MAX_ENI >= LT_ENI_COUNT )) || {
  echo "ERROR: Target supports at most $MAX_ENI ENI(s), but Launch Template configures $LT_ENI_COUNT." >&2; exit 1;
}
if jq -e '(.EnaSupport == true) or any(.NetworkInterfaces[]?; .EnaSrdSpecification != null)' <<<"$LT_DATA" >/dev/null; then
  ENA_SUPPORT="$(jq -r '.InstanceTypes[0].NetworkInfo.EnaSupport // "unsupported"' <<<"$TARGET_INFO")"
  [[ "$ENA_SUPPORT" != unsupported ]] || {
    echo "ERROR: Target instance type does not support the ENA features configured by the Launch Template." >&2; exit 1;
  }
fi
if jq -e 'any(.NetworkInterfaces[]?; .InterfaceType == "efa")' <<<"$LT_DATA" >/dev/null; then
  jq -e '.InstanceTypes[0].NetworkInfo.EfaSupported == true' <<<"$TARGET_INFO" >/dev/null || {
    echo "ERROR: Launch Template requests EFA but target instance type does not support EFA." >&2; exit 1;
  }
fi

# Validate EBS optimization and instance-store mappings where those features
# are explicitly requested by the Launch Template.
if jq -e '.EbsOptimized == true' <<<"$LT_DATA" >/dev/null; then
  EBS_SUPPORT="$(jq -r '.InstanceTypes[0].EbsInfo.EbsOptimizedSupport // "unsupported"' <<<"$TARGET_INFO")"
  [[ "$EBS_SUPPORT" != unsupported ]] || { echo "ERROR: Target instance type does not support EBS optimization." >&2; exit 1; }
fi
if jq -e 'any(.BlockDeviceMappings[]?; ((.VirtualName // "") | startswith("ephemeral")))' <<<"$LT_DATA" >/dev/null; then
  STORE_GB="$(jq -r '.InstanceTypes[0].InstanceStorageInfo.TotalSizeInGB // 0' <<<"$TARGET_INFO")"
  (( STORE_GB > 0 )) || { echo "ERROR: Launch Template maps instance-store devices, but target has no instance store." >&2; exit 1; }
fi

# Validate AZ offerings and subnet free IPs for the configured refresh surge.
SUBNET_IDS="$(jq -r '.AutoScalingGroups[0].VPCZoneIdentifier // "" | split(",") | .[] | select(length > 0)' <<<"$ASG_JSON")"
[[ -n "$SUBNET_IDS" ]] || { echo "ERROR: ASG has no VPC subnets configured." >&2; exit 1; }
mapfile -t SUBNET_ID_ARRAY <<< "$SUBNET_IDS"
SUBNET_JSON="$(aws ec2 describe-subnets --region "$AWS_REGION" --subnet-ids "${SUBNET_ID_ARRAY[@]}" --output json)"
AZS="$(jq -r '.Subnets[].AvailabilityZone' <<<"$SUBNET_JSON" | sort -u)"
AZ_COUNT="$(printf '%s\n' "$AZS" | grep -c .)"
(( AZ_COUNT > 0 )) || { echo "ERROR: Could not resolve ASG subnet Availability Zones." >&2; exit 1; }
SURGE=$(( (DESIRED * ASG_MAX_HEALTHY_PERCENTAGE + 99) / 100 ))
(( SURGE <= MAX_SIZE )) || {
  echo "ERROR: max_size ($MAX_SIZE) cannot accommodate refresh surge ($SURGE). Increase Terraform-managed max_size before retrying." >&2; exit 1;
}
MIN_IPS_PER_AZ=$(( (SURGE + AZ_COUNT - 1) / AZ_COUNT ))
while IFS=$'\t' read -r AZ FREE_IPS; do
  (( FREE_IPS >= MIN_IPS_PER_AZ )) || {
    echo "ERROR: Subnets in AZ $AZ have $FREE_IPS free IPv4 addresses combined; at least $MIN_IPS_PER_AZ are needed for the planned refresh surge." >&2
    exit 1
  }
done < <(jq -r '[.Subnets[]] | group_by(.AvailabilityZone)[] | [.[0].AvailabilityZone, (map(.AvailableIpAddressCount) | add)] | @tsv' <<<"$SUBNET_JSON")

for AZ in $AZS; do
  OFFERING_COUNT="$(aws ec2 describe-instance-type-offerings --region "$AWS_REGION" --location-type availability-zone --filters "Name=instance-type,Values=$TARGET_INSTANCE_TYPE" "Name=location,Values=$AZ" --query 'length(InstanceTypeOfferings)' --output text)"
  [[ "$OFFERING_COUNT" =~ ^[0-9]+$ ]] || { echo "ERROR: Could not verify $TARGET_INSTANCE_TYPE offering in $AZ." >&2; exit 1; }
  (( OFFERING_COUNT > 0 )) || { echo "ERROR: $TARGET_INSTANCE_TYPE is not offered in ASG Availability Zone $AZ." >&2; exit 1; }
  echo "Validated $TARGET_INSTANCE_TYPE offering in $AZ."
done

echo "Validated LT baseline: IAM profile, security groups, IMDSv2, ENI count, EBS/instance-store requirements."
echo "ASG=$ASG_NAME current_type=$SOURCE_TYPE target_type=$TARGET_INSTANCE_TYPE AMI=$AMI_ID desired=$DESIRED max=$MAX_SIZE"

NEW_VERSION="$(aws ec2 create-launch-template-version --region "$AWS_REGION" --launch-template-id "$ASG_LT_ID" --source-version "$SOURCE_VERSION" --version-description "Instance type $TARGET_INSTANCE_TYPE" --launch-template-data "$(jq -nc --arg type "$TARGET_INSTANCE_TYPE" '{InstanceType:$type}')" --query 'LaunchTemplateVersion.VersionNumber' --output text)"
[[ "$NEW_VERSION" =~ ^[0-9]+$ ]] || { echo "ERROR: Could not create a numeric Launch Template version." >&2; exit 1; }

# Verify AWS inherited every original Launch Template field; only InstanceType
# is allowed to differ in this new version.
NEW_LT="$(aws ec2 describe-launch-template-versions --region "$AWS_REGION" --launch-template-id "$ASG_LT_ID" --versions "$NEW_VERSION" --output json)"
NEW_DATA="$(jq -c '.LaunchTemplateVersions[0].LaunchTemplateData' <<<"$NEW_LT")"
SOURCE_NORMALIZED="$(jq -S 'del(.InstanceType)' <<<"$LT_DATA")"
NEW_NORMALIZED="$(jq -S 'del(.InstanceType)' <<<"$NEW_DATA")"
[[ "$SOURCE_NORMALIZED" == "$NEW_NORMALIZED" ]] || {
  echo "ERROR: New Launch Template version changed fields other than InstanceType. Refusing rollout." >&2
  exit 1
}
[[ "$(jq -r '.InstanceType' <<<"$NEW_DATA")" == "$TARGET_INSTANCE_TYPE" ]] || {
  echo "ERROR: New Launch Template version does not contain requested instance type." >&2; exit 1;
}

aws autoscaling update-auto-scaling-group --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --launch-template "LaunchTemplateId=$ASG_LT_ID,Version=$NEW_VERSION"

CONFIG="$(mktemp)"
trap 'rm -f "$CONFIG"' EXIT
jq -n --arg name "$ASG_NAME" --arg lt "$ASG_LT_ID" --arg version "$NEW_VERSION" \
  --argjson warmup "$ASG_INSTANCE_WARMUP_SECONDS" --argjson min "$ASG_MIN_HEALTHY_PERCENTAGE" --argjson max "$ASG_MAX_HEALTHY_PERCENTAGE" \
  '{AutoScalingGroupName:$name,DesiredConfiguration:{LaunchTemplate:{LaunchTemplateId:$lt,Version:$version}},Preferences:{InstanceWarmup:$warmup,MinHealthyPercentage:$min,MaxHealthyPercentage:$max,AutoRollback:true,SkipMatching:true,ScaleInProtectedInstances:"Wait",StandbyInstances:"Wait"}}' > "$CONFIG"

if ! REFRESH_ID="$(aws autoscaling start-instance-refresh --region "$AWS_REGION" --cli-input-json "file://$CONFIG" --query InstanceRefreshId --output text)"; then
  echo "ERROR: Could not start Instance Refresh; restoring Launch Template version $SOURCE_VERSION." >&2
  aws autoscaling update-auto-scaling-group --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --launch-template "LaunchTemplateId=$ASG_LT_ID,Version=$SOURCE_VERSION"
  exit 1
fi
[[ -n "$REFRESH_ID" && "$REFRESH_ID" != None ]] || { echo "ERROR: AWS did not return an Instance Refresh ID." >&2; exit 1; }

START="$(date +%s)"
ROLLBACK_REQUESTED=false
while true; do
  STATE="$(aws autoscaling describe-instance-refreshes --region "$AWS_REGION" --auto-scaling-group-name "$ASG_NAME" --instance-refresh-ids "$REFRESH_ID" --output json)"
  STATUS="$(jq -r '.InstanceRefreshes[0].Status // "Unknown"' <<<"$STATE")"
  PERCENT="$(jq -r '.InstanceRefreshes[0].PercentageComplete // 0' <<<"$STATE")"
  echo "Instance Refresh $REFRESH_ID: $STATUS ($PERCENT%)"
  case "$STATUS" in
    Successful) break ;;
    Failed|Cancelled|RollbackFailed|RollbackSuccessful)
      echo "ERROR: Instance Refresh ended with $STATUS. SSM metadata was not changed." >&2
      exit 1 ;;
    Pending|InProgress|Cancelling|RollbackInProgress) ;;
    *) echo "ERROR: Unexpected refresh status $STATUS." >&2; exit 1 ;;
  esac
  NOW="$(date +%s)"
  if (( NOW - START >= ASG_REFRESH_TIMEOUT_SECONDS )) && [[ "$ROLLBACK_REQUESTED" == false ]]; then
    aws autoscaling rollback-instance-refresh --region "$AWS_REGION" --instance-refresh-id "$REFRESH_ID" >/dev/null
    ROLLBACK_REQUESTED=true
    START="$(date +%s)"
  elif (( NOW - START >= ASG_REFRESH_TIMEOUT_SECONDS )) && [[ "$ROLLBACK_REQUESTED" == true ]]; then
    echo "ERROR: Rollback timed out; manual investigation required." >&2
    exit 1
  fi
  sleep "$ASG_REFRESH_POLL_SECONDS"
done

FINAL="$(aws autoscaling describe-auto-scaling-groups --region "$AWS_REGION" --auto-scaling-group-names "$ASG_NAME" --output json)"
FINAL_VERSION="$(jq -r '.AutoScalingGroups[0].LaunchTemplate.Version // empty' <<<"$FINAL")"
[[ "$FINAL_VERSION" == "$NEW_VERSION" ]] || { echo "ERROR: ASG version mismatch after refresh; metadata not updated." >&2; exit 1; }
put_parameter "$PREFIX/launch_template/version" "$NEW_VERSION"
put_parameter "$PREFIX/launch_template/instance_type" "$TARGET_INSTANCE_TYPE"
echo "SUCCESS: ASG now uses $TARGET_INSTANCE_TYPE via Launch Template version $NEW_VERSION."
