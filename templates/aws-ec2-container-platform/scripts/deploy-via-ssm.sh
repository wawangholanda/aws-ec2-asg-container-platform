#!/usr/bin/env bash
# Shared-fleet Blue/Green deployment coordinator for Public and Internal ALBs.
set -Eeuo pipefail
IMAGE_REF="${1:?Usage: deploy-via-ssm.sh IMAGE_REF ENV_PARAMETER_NAME}"
ENV_PARAMETER_NAME="${2:?Usage: deploy-via-ssm.sh IMAGE_REF ENV_PARAMETER_NAME}"
: "${AWS_REGION:?}"; : "${DEPLOY_ENVIRONMENT:?}"; : "${SERVICE_NAME:?}"; : "${IMAGE_REPOSITORY:?}"
: "${PUBLIC_TG_BLUE_ARN:?}"; : "${PUBLIC_TG_GREEN_ARN:?}"
: "${INTERNAL_TG_BLUE_ARN:?}"; : "${INTERNAL_TG_GREEN_ARN:?}"
: "${PUBLIC_STAGING_RULE_ARN:?}"; : "${INTERNAL_STAGING_RULE_ARN:?}"
: "${PUBLIC_PRODUCTION_RULE_ARN:?}"; : "${INTERNAL_PRODUCTION_RULE_ARN:?}"
: "${SSM_PARAMETER_ROOT:=/ec2-container-platform/services/$SERVICE_NAME}"
: "${APP_VERSION:?APP_VERSION is required for the atomic production deployment state}"
: "${SSM_TARGET_TAG_KEY:=Service}"; : "${SSM_TARGET_TAG_VALUE:=$SERVICE_NAME}"
: "${ALB_HEALTH_TIMEOUT_SECONDS:=600}"; : "${TARGET_DRAIN_TIMEOUT_SECONDS:=600}"
: "${SSM_COMMAND_TIMEOUT_SECONDS:=1800}"
SSM_DOCUMENT_NAME="EC2ContainerPlatform-Deploy-v1"
SSM_DOCUMENT_VERSION="1"
: "${RUN_DATABASE_MIGRATIONS:=false}"
[[ "$RUN_DATABASE_MIGRATIONS" == true || "$RUN_DATABASE_MIGRATIONS" == false ]] || { echo "RUN_DATABASE_MIGRATIONS must be true or false" >&2; exit 2; }
for c in aws jq; do command -v "$c" >/dev/null || { echo "ERROR: $c required" >&2; exit 1; }; done
[[ "$DEPLOY_ENVIRONMENT" == staging || "$DEPLOY_ENVIRONMENT" == production ]] || { echo "Invalid DEPLOY_ENVIRONMENT" >&2; exit 2; }
IMAGE_DIGEST="${IMAGE_REF#"$IMAGE_REPOSITORY@sha256:"}"
[[ "$IMAGE_DIGEST" =~ ^[a-f0-9]{64}$ && "$IMAGE_REF" == "$IMAGE_REPOSITORY@sha256:$IMAGE_DIGEST" ]] || { echo "IMAGE_REF must be exactly one immutable sha256 digest within IMAGE_REPOSITORY" >&2; exit 2; }
[[ "$ENV_PARAMETER_NAME" == "$SSM_PARAMETER_ROOT/$DEPLOY_ENVIRONMENT/app/env" ]] || { echo "Unexpected environment parameter path" >&2; exit 2; }

STATE_PARAM="$SSM_PARAMETER_ROOT/deployment/state"
OLD_STATE_JSON="$(aws ssm get-parameter --region "$AWS_REGION" --name "$STATE_PARAM" --query Parameter.Value --output text)"
jq -e '
  .schema_version == 1
  and (.active_slot == "blue" or .active_slot == "green")
  and (.image_ref | type == "string")
  and (.image_ref == "" or (.image_ref | test("@sha256:[a-f0-9]{64}$")) )
  and (.version | type == "string" and length > 0)
  and (.updated_at | type == "string" and length > 0)
' <<<"$OLD_STATE_JSON" >/dev/null || {
  echo "ERROR: deployment/state is invalid or does not contain an immutable image digest." >&2
  exit 1
}
ACTIVE="$(jq -er '.active_slot' <<<"$OLD_STATE_JSON")"
CANDIDATE=blue
[[ "$ACTIVE" == blue ]] && CANDIDATE=green || CANDIDATE=blue
OLD="$ACTIVE"
tg() { case "$1:$2" in public:blue) echo "$PUBLIC_TG_BLUE_ARN";; public:green) echo "$PUBLIC_TG_GREEN_ARN";; internal:blue) echo "$INTERNAL_TG_BLUE_ARN";; internal:green) echo "$INTERNAL_TG_GREEN_ARN";; *) return 2;; esac; }
PUB_NEW="$(tg public "$CANDIDATE")"; INT_NEW="$(tg internal "$CANDIDATE")"
PUB_OLD="$(tg public "$OLD")"; INT_OLD="$(tg internal "$OLD")"

instances() {
 aws ec2 describe-instances --region "$AWS_REGION" --filters "Name=tag:$SSM_TARGET_TAG_KEY,Values=$SSM_TARGET_TAG_VALUE" "Name=instance-state-name,Values=running" --query 'Reservations[].Instances[].InstanceId' --output json | jq -r '.[]' | sort -u
}
IDS="$(instances)"; [[ -n "$IDS" ]] || { echo "No running service instances found" >&2; exit 1; }
COUNT="$(wc -l <<<"$IDS" | tr -d ' ')"
check_fleet() { [[ "$IDS" == "$(instances)" ]] || { echo "Fleet membership changed during deployment" >&2; return 1; }; }
wait_ssm() {
 local id="$1" end=$((SECONDS+SSM_COMMAND_TIMEOUT_SECONDS)) data total pending failed ok
 while (( SECONDS < end )); do
  data="$(aws ssm list-command-invocations --region "$AWS_REGION" --command-id "$id" --details --output json)"
  total="$(jq '.CommandInvocations|length' <<<"$data")"
  pending="$(jq '[.CommandInvocations[]|select(.Status=="Pending" or .Status=="InProgress" or .Status=="Delayed" or .Status=="Cancelling")]|length' <<<"$data")"
  failed="$(jq '[.CommandInvocations[]|select(.Status=="Failed" or .Status=="TimedOut" or .Status=="Cancelled" or .Status=="Undeliverable" or .Status=="Terminated")]|length' <<<"$data")"
  if (( failed )); then jq -r '.CommandInvocations[]|select(.Status!="Success")|[.InstanceId,.Status,.CommandPlugins[0].Output,.CommandPlugins[0].StandardErrorContent]|@tsv' <<<"$data" >&2; return 1; fi
  if (( total==COUNT && pending==0 )); then ok="$(jq '[.CommandInvocations[]|select(.Status=="Success")]|length' <<<"$data")"; (( ok==COUNT )) && return 0; fi
  sleep 5
 done
 printf "Timed out waiting for SSM command %s (expected=%s, received=%s, pending=%s, failed=%s, success=%s)\\nLast SSM response: %s\\n" "$id" "$COUNT" "${total:-unknown}" "${pending:-unknown}" "${failed:-unknown}" "${ok:-unknown}" "${data:-<none>}" >&2; return 1
}
ssm_parameters() {
 local operation="$1" slot="$2"
 jq -cn --arg environment "$DEPLOY_ENVIRONMENT" --arg operation "$operation" \
   --arg image "$IMAGE_REF" --arg version "$APP_VERSION" --arg slot "$slot" \
   '{Environment:[$environment],Operation:[$operation],ImageUri:[$image],Version:[$version],TargetSlot:[$slot]}'
}

send_fleet() {
 local comment="$1" operation="$2" slot="$3" id parameters
 parameters="$(ssm_parameters "$operation" "$slot")"
 id="$(aws ssm send-command --region "$AWS_REGION" --targets "Key=tag:$SSM_TARGET_TAG_KEY,Values=$SSM_TARGET_TAG_VALUE" --document-name "$SSM_DOCUMENT_NAME" --document-version "$SSM_DOCUMENT_VERSION" --comment "$comment" --max-concurrency 100% --max-errors 0 --parameters "$parameters" --query Command.CommandId --output text)"
 [[ -n "$id" && "$id" != None ]] || return 1
 echo "SSM command: $id (document=$SSM_DOCUMENT_NAME version=$SSM_DOCUMENT_VERSION operation=$operation slot=$slot)"
 wait_ssm "$id"
}

send_single() {
 local comment="$1" instance_id="$2" operation="$3" slot="$4" command_id status end stderr parameters
 parameters="$(ssm_parameters "$operation" "$slot")"
 command_id="$(aws ssm send-command --region "$AWS_REGION" --instance-ids "$instance_id" --document-name "$SSM_DOCUMENT_NAME" --document-version "$SSM_DOCUMENT_VERSION" --comment "$comment" --max-errors 0 --parameters "$parameters" --query Command.CommandId --output text)"
 [[ -n "$command_id" && "$command_id" != None ]] || return 1
 echo "Single-instance SSM command: $command_id ($instance_id)"
 end=$((SECONDS + SSM_COMMAND_TIMEOUT_SECONDS))
 while (( SECONDS < end )); do
  status="$(aws ssm get-command-invocation --region "$AWS_REGION" --command-id "$command_id" --instance-id "$instance_id" --query Status --output text 2>/dev/null || true)"
  case "$status" in
   Success) return 0 ;;
   Failed|TimedOut|Cancelled|Undeliverable|Terminated)
    stderr="$(aws ssm get-command-invocation --region "$AWS_REGION" --command-id "$command_id" --instance-id "$instance_id" --query StandardErrorContent --output text 2>/dev/null || true)"
    echo "One-time database migration failed on $instance_id: $stderr" >&2
    return 1
    ;;
   Pending|InProgress|Delayed|Cancelling|"") sleep 5 ;;
   *) echo "Unexpected SSM invocation status: $status" >&2; return 1 ;;
  esac
 done
 echo "Timed out waiting for one-time database migration on $instance_id." >&2
 return 1
}
wait_tg() {
 local arn="$1" end=$((SECONDS+ALB_HEALTH_TIMEOUT_SECONDS)) data healthy missing
 while (( SECONDS<end )); do
  data="$(aws elbv2 describe-target-health --region "$AWS_REGION" --target-group-arn "$arn" --output json)"
  healthy="$(jq -r '[.TargetHealthDescriptions[]|select(.TargetHealth.State=="healthy")|.Target.Id]|unique|sort|.[]' <<<"$data")"
  missing="$(comm -23 <(sort <<<"$IDS") <(sort <<<"$healthy") || true)"
  [[ -z "$missing" ]] && return 0
  echo "Waiting for $arn; pending targets: $missing"; sleep 10
 done
 echo "Target group failed readiness: $arn" >&2; return 1
}

wait_tg_drained() {
 local arn="$1" end=$((SECONDS+TARGET_DRAIN_TIMEOUT_SECONDS)) data pending
 local ids_json
 ids_json="$(jq -Rn --arg ids "$IDS" '$ids | split("\n") | map(select(length>0))')"
 while (( SECONDS<end )); do
  data="$(aws elbv2 describe-target-health --region "$AWS_REGION" --target-group-arn "$arn" --output json)"
  pending="$(jq --argjson ids "$ids_json" '[.TargetHealthDescriptions[] | select(.Target.Id as $id | ($ids | index($id)) != null) | select(.TargetHealth.State != "unused")] | length' <<<"$data")"
  (( pending == 0 )) && return 0
  echo "Waiting for ALB deregistration/draining on $arn; remaining targets: $pending"
  sleep 5
 done
 echo "Timed out waiting for target deregistration/draining: $arn" >&2
 return 1
}

echo "Production active slot=$ACTIVE; deploying candidate=$CANDIDATE."
HELPER="$(dirname "$0")/alb-routing.sh"; chmod 0755 "$HELPER"

if [[ "$DEPLOY_ENVIRONMENT" == staging ]]; then
 send_fleet "$SERVICE_NAME staging deployment ($CANDIDATE)" deploy "$CANDIDATE"
 check_fleet
 wait_tg "$PUB_NEW"; wait_tg "$INT_NEW"; check_fleet
 if [[ "$RUN_DATABASE_MIGRATIONS" == true ]]; then
  FIRST_ID="$(head -n1 <<<"$IDS")"
  send_single "$SERVICE_NAME one-time staging database migration" "$FIRST_ID" migrate "$CANDIDATE"
 fi
 bash "$HELPER" forward-pair "$PUBLIC_STAGING_RULE_ARN" "$INTERNAL_STAGING_RULE_ARN" "$PUB_NEW" "$INT_NEW" "$PUB_OLD" "$INT_OLD"
 echo "Staging ready on $CANDIDATE; production remains on $ACTIVE."
 exit 0
fi

# Do not expose a candidate with production secrets through staging listeners.
bash "$HELPER" maintenance-pair "$PUBLIC_STAGING_RULE_ARN" "$INTERNAL_STAGING_RULE_ARN"
send_fleet "$SERVICE_NAME production configuration ($CANDIDATE)" deploy "$CANDIDATE"
check_fleet
wait_tg "$PUB_NEW"; wait_tg "$INT_NEW"; check_fleet
if [[ "$RUN_DATABASE_MIGRATIONS" == true ]]; then
 FIRST_ID="$(head -n1 <<<"$IDS")"
 send_single "$SERVICE_NAME one-time production database migration" "$FIRST_ID" migrate "$CANDIDATE"
fi

# Switch both production listeners. The helper rolls both back if either fails.
bash "$HELPER" forward-pair "$PUBLIC_PRODUCTION_RULE_ARN" "$INTERNAL_PRODUCTION_RULE_ARN" "$PUB_NEW" "$INT_NEW" "$PUB_OLD" "$INT_OLD"
NEW_STATE_JSON="$(jq -cn --arg slot "$CANDIDATE" --arg image "$IMAGE_REF" --arg version "$APP_VERSION" '{schema_version:1,active_slot:$slot,image_ref:$image,version:$version,updated_at:(now|todateiso8601)}')"
if ! aws ssm put-parameter --region "$AWS_REGION" --name "$STATE_PARAM" --type String --value "$NEW_STATE_JSON" --overwrite >/dev/null; then
 echo "Could not update active-slot state; rolling both production rules back." >&2
 bash "$HELPER" forward-pair "$PUBLIC_PRODUCTION_RULE_ARN" "$INTERNAL_PRODUCTION_RULE_ARN" "$PUB_OLD" "$INT_OLD" "$PUB_NEW" "$INT_NEW" || echo "CRITICAL: inspect both production rules and active-slot SSM now." >&2
 exit 1
fi

if ! send_fleet "$SERVICE_NAME synchronize Health Agent and active slot" health-sync "$CANDIDATE"; then
 echo "ERROR: Could not update the local active-slot marker on the complete fleet; rolling state and production routes back." >&2
 aws ssm put-parameter --region "$AWS_REGION" --name "$STATE_PARAM" --type String --value "$OLD_STATE_JSON" --overwrite >/dev/null || \
   echo "CRITICAL: Could not restore active-slot SSM value; inspect it immediately." >&2
 bash "$HELPER" forward-pair "$PUBLIC_PRODUCTION_RULE_ARN" "$INTERNAL_PRODUCTION_RULE_ARN" "$PUB_OLD" "$INT_OLD" "$PUB_NEW" "$INT_NEW" || \
   echo "CRITICAL: Could not restore both production ALB rules; inspect them immediately." >&2
 send_fleet "$SERVICE_NAME restore old Health Agent state" health-sync "$OLD" || echo "CRITICAL: Could not restore every local active-slot marker." >&2
 exit 1
fi
# Deregister the old slot from both application target groups on every instance.
# ALB target deregistration now performs real connection draining before cleanup.
while IFS= read -r instance_id; do
  [[ -n "$instance_id" ]] || continue
  aws elbv2 deregister-targets --region "$AWS_REGION" --target-group-arn "$PUB_OLD" --targets "Id=$instance_id"
  aws elbv2 deregister-targets --region "$AWS_REGION" --target-group-arn "$INT_OLD" --targets "Id=$instance_id"
done <<<"$IDS"
check_fleet
wait_tg_drained "$PUB_OLD"
wait_tg_drained "$INT_OLD"
send_fleet "$SERVICE_NAME remove drained old slot" cleanup "$OLD"
echo "Production promotion complete: both ALBs and atomic SSM state use $CANDIDATE. Old-slot targets were drained before container cleanup; staging remains in maintenance until next staging deploy."
