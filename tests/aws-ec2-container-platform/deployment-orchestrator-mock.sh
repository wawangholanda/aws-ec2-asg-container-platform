#!/usr/bin/env bash
# End-to-end simulation of deploy-via-ssm.sh using a local AWS CLI stub.
# No AWS credentials, network calls, or real infrastructure are used.
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CICD_ROOT="${PLATFORM_CICD_ROOT:-$WORKSPACE_ROOT}"
DEPLOY="$CICD_ROOT/templates/aws-ec2-container-platform/scripts/deploy-via-ssm.sh"
HELPER="$CICD_ROOT/templates/aws-ec2-container-platform/scripts/alb-routing.sh"
[[ -x "$DEPLOY" && -x "$HELPER" ]] || { echo "ERROR: shared deployment assets not found under $CICD_ROOT" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export MOCK_ROOT="$TMP/state" MOCK_LOG="$TMP/aws.log"
mkdir -p "$MOCK_ROOT/rules" "$MOCK_ROOT/deregistered"
cat > "$TMP/aws" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
service="${1:-}"; sub="${2:-}"; shift 2 || true
args="$*"
getarg() {
  local key="$1"; shift
  while (($#)); do
    if [[ "$1" == "$key" ]]; then printf '%s' "${2:-}"; return 0; fi
    shift
  done
  return 1
}
log() { printf '%s %s\n' "$service/$sub" "$args" >> "$MOCK_LOG"; }
rule_file() { printf '%s' "$1" | tr '/:' '__'; }
case "$service/$sub" in
  ec2/describe-instances)
    log
    jq -cn '["i-mock-a","i-mock-b"]'
    ;;
  ssm/get-parameter)
    log
    if [[ -f "$MOCK_ROOT/deployment-state.json" ]]; then
      cat "$MOCK_ROOT/deployment-state.json"
    else
      active="$(cat "$MOCK_ROOT/active-slot" 2>/dev/null || printf blue)"
      jq -cn --arg active "$active" '{schema_version:1,active_slot:$active,image_ref:"registry.example/sample-api@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",version:"bootstrap",updated_at:"2026-12-08T00:00:00Z"}'
    fi
    ;;
  ssm/put-parameter)
    log
    value="$(getarg --value "$@")"
    printf '%s' "$value" > "$MOCK_ROOT/deployment-state.json"
    jq -r '.active_slot' <<<"$value" > "$MOCK_ROOT/active-slot"
    ;;
  ssm/send-command)
    log
    printf 'mock-command-%s\n' "$(($(find "$MOCK_ROOT" -maxdepth 1 -name 'mock-command-*' | wc -l)+1))" > "$MOCK_ROOT/last-command"
    id="$(cat "$MOCK_ROOT/last-command")"
    comment="$(getarg --comment "$@")"
    status=Success
    if [[ -n "${MOCK_FAIL_COMMENT:-}" && "$comment" == *"$MOCK_FAIL_COMMENT"* ]]; then status=Failed; fi
    printf '%s\n' "$status" > "$MOCK_ROOT/$id"
    printf '%s\n' "$id"
    ;;
  ssm/list-command-invocations)
    log
    id="$(getarg --command-id "$@")"
    status="$(cat "$MOCK_ROOT/$id")"
    jq -cn --arg status "$status" '{CommandInvocations:[{InstanceId:"i-mock-a",Status:$status,CommandPlugins:[{Output:"mock output",StandardErrorContent:"mock stderr"}]},{InstanceId:"i-mock-b",Status:$status,CommandPlugins:[{Output:"mock output",StandardErrorContent:"mock stderr"}]}]}'
    ;;
  ssm/get-command-invocation)
    log
    id="$(getarg --command-id "$@")"
    status="$(cat "$MOCK_ROOT/$id")"
    if [[ "$(getarg --query "$@")" == "StandardErrorContent" ]]; then printf ''; else printf '%s' "$status"; fi
    ;;
  elbv2/describe-target-health)
    log
    arn="$(getarg --target-group-arn "$@")"
    if [[ -f "$MOCK_ROOT/deregistered/$(rule_file "$arn")" ]]; then
      jq -cn '{TargetHealthDescriptions:[]}'
    else
      state=healthy
      if [[ -n "${MOCK_UNHEALTHY_TG:-}" && "$arn" == "$MOCK_UNHEALTHY_TG" ]]; then state=initial; fi
      jq -cn --arg state "$state" '{TargetHealthDescriptions:[{Target:{Id:"i-mock-a"},TargetHealth:{State:$state}},{Target:{Id:"i-mock-b"},TargetHealth:{State:$state}}]}'
    fi
    ;;
  elbv2/deregister-targets)
    log
    arn="$(getarg --target-group-arn "$@")"
    mkdir -p "$MOCK_ROOT/deregistered"
    touch "$MOCK_ROOT/deregistered/$(rule_file "$arn")"
    ;;
  elbv2/register-targets)
    log
    arn="$(getarg --target-group-arn "$@")"
    rm -f "$MOCK_ROOT/deregistered/$(rule_file "$arn")"
    ;;
  elbv2/describe-rules)
    log
    rule="$(getarg --rule-arns "$@")"
    file="$MOCK_ROOT/rules/$(rule_file "$rule").json"
    jq -cn --arg arn "$rule" --slurpfile a "$file" '{Rules:[{RuleArn:$arn,Actions:$a[0]}]}'
    ;;
  elbv2/modify-rule)
    rule="$(getarg --rule-arn "$@")"
    actions="$(getarg --actions "$@")"
    log
    if [[ -n "${MOCK_FAIL_RULE:-}" && "$rule" == "$MOCK_FAIL_RULE" && ! -f "$MOCK_ROOT/fail-once" ]]; then
      touch "$MOCK_ROOT/fail-once"
      echo "injected modify-rule failure" >&2
      exit 42
    fi
    printf '%s\n' "$actions" | jq . > "$MOCK_ROOT/rules/$(rule_file "$rule").json"
    ;;
  *)
    echo "Unexpected mock AWS command: $service/$sub $args" >&2
    exit 90
    ;;
esac
MOCK
cat > "$TMP/sleep" <<'MOCK'
#!/usr/bin/env bash
exit 0
MOCK
chmod +x "$TMP/aws" "$TMP/sleep"
export PATH="$TMP:$PATH" AWS_REGION="ap-southeast-3"
export SERVICE_NAME="sample-api" IMAGE_REPOSITORY="registry.example/sample-api"
export IMAGE_REF="registry.example/sample-api@sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
export APP_VERSION="test-123"
export SSM_PARAMETER_ROOT="/ec2-container-platform/services/sample-api"
export SSM_TARGET_TAG_KEY="Service" SSM_TARGET_TAG_VALUE="sample-api"
export APP_DIR="$TMP/app" ALB_HEALTH_TIMEOUT_SECONDS=2 SSM_COMMAND_TIMEOUT_SECONDS=5 OLD_SLOT_DRAIN_WAIT_SECONDS=0
export PUBLIC_TG_BLUE_ARN="tg-public-blue" PUBLIC_TG_GREEN_ARN="tg-public-green"
export INTERNAL_TG_BLUE_ARN="tg-internal-blue" INTERNAL_TG_GREEN_ARN="tg-internal-green"
export PUBLIC_STAGING_RULE_ARN="rule-public-staging" INTERNAL_STAGING_RULE_ARN="rule-internal-staging"
export PUBLIC_PRODUCTION_RULE_ARN="rule-public-production" INTERNAL_PRODUCTION_RULE_ARN="rule-internal-production"
mkdir -p "$MOCK_ROOT/rules"
rules=( "$PUBLIC_STAGING_RULE_ARN" "$INTERNAL_STAGING_RULE_ARN" "$PUBLIC_PRODUCTION_RULE_ARN" "$INTERNAL_PRODUCTION_RULE_ARN" )
rule_file() { printf '%s' "$1" | tr '/:' '__'; }
init() {
  rm -f "$MOCK_ROOT"/rules/*.json "$MOCK_ROOT"/deregistered/* "$MOCK_ROOT"/deployment-state.json "$MOCK_ROOT"/active-slot "$MOCK_ROOT"/last-command "$MOCK_ROOT"/command-* "$MOCK_ROOT"/mock-command-* "$MOCK_ROOT"/fail-once "$MOCK_LOG"
  printf blue > "$MOCK_ROOT/active-slot"
  for i in "${!rules[@]}"; do
    rule="${rules[$i]}"
    case "$i" in
      0) tg="tg-public-blue" ;;
      1) tg="tg-internal-blue" ;;
      2) tg="tg-public-blue" ;;
      3) tg="tg-internal-blue" ;;
    esac
    jq -cn --arg tg "$tg" '[{Type:"forward",TargetGroupArn:$tg}]' > "$MOCK_ROOT/rules/$(rule_file "$rule").json"
  done
  unset MOCK_FAIL_RULE MOCK_FAIL_COMMENT MOCK_UNHEALTHY_TG
}
active() { cat "$MOCK_ROOT/active-slot"; }
assert_forward() {
  local rule="$1" tg="$2"
  jq -e --arg tg "$tg" '
    map(if type == "string" then (try fromjson catch .) else . end)
    | flatten
    | any(.[]; 
        type == "object"
        and .Type == "forward"
        and (
          if .TargetGroupArn != null
          then .TargetGroupArn == $tg
          else any(.ForwardConfig.TargetGroups[]?; .TargetGroupArn == $tg and ((.Weight // 1) > 0))
          end
        )
      )
  ' "$MOCK_ROOT/rules/$(rule_file "$rule").json" >/dev/null
}
assert_maintenance() {
  jq -e '
    map(if type == "string" then (try fromjson catch .) else . end)
    | flatten
    | any(.[]; type == "object" and .Type=="fixed-response" and .FixedResponseConfig.StatusCode=="503")
  ' "$MOCK_ROOT/rules/$(rule_file "$1").json" >/dev/null
}
pass() { printf 'PASS: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# Staging success: only staging rules change; production and active state remain.
init
DEPLOY_ENVIRONMENT=staging bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/staging/app/env"
assert_forward "$PUBLIC_STAGING_RULE_ARN" tg-public-green
assert_forward "$INTERNAL_STAGING_RULE_ARN" tg-internal-green
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-blue
[[ "$(active)" == blue ]] || fail "staging must not change active slot"
pass "staging success switches staging pair only"
! grep -q "one-time staging database migration" "$MOCK_LOG" || fail "database migrations must remain disabled by default"

# Optional database migration is invoked once on one selected instance before routing.
init
export RUN_DATABASE_MIGRATIONS=true
DEPLOY_ENVIRONMENT=staging bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/staging/app/env"
grep -q 'one-time staging database migration' "$MOCK_LOG" || fail "enabled staging migration must use a single-instance SSM command"
grep -q 'migrate' "$MOCK_LOG" || fail "single-instance SSM command must select migration mode"
pass "optional database migration runs once before staging routing"
unset RUN_DATABASE_MIGRATIONS

# Production success: staging maintenance precedes production deployment; active slot flips.
init
DEPLOY_ENVIRONMENT=production bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/production/app/env"
assert_maintenance "$PUBLIC_STAGING_RULE_ARN"
assert_maintenance "$INTERNAL_STAGING_RULE_ARN"
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-green
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-green
[[ "$(active)" == green ]] || fail "production active slot must become green"
maintenance_line="$(grep -n 'modify-rule.*rule-public-staging' "$MOCK_LOG" | head -1 | cut -d: -f1)"
prod_send_line="$(grep -n 'ssm/send-command.*production configuration' "$MOCK_LOG" | head -1 | cut -d: -f1)"
[[ -n "$maintenance_line" && -n "$prod_send_line" && "$maintenance_line" -lt "$prod_send_line" ]] || fail "maintenance must precede production config deployment"
pass "production success switches production pair and active slot after maintenance"

# Production: injected Internal production rule failure must rollback both and keep active=blue.
init
export MOCK_FAIL_RULE="$INTERNAL_PRODUCTION_RULE_ARN"
if DEPLOY_ENVIRONMENT=production bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/production/app/env"; then
  fail "production should fail when Internal ALB update fails"
fi
unset MOCK_FAIL_RULE
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-blue
[[ "$(active)" == blue ]] || fail "active slot must remain blue after routing failure"
pass "production Internal ALB failure rolls back both production rules"

# Production: failed remote production deployment must not switch production routes or active state.
init
export MOCK_FAIL_COMMENT="production configuration"
if DEPLOY_ENVIRONMENT=production bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/production/app/env"; then
  fail "production should fail when SSM deployment fails"
fi
unset MOCK_FAIL_COMMENT
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-blue
[[ "$(active)" == blue ]] || fail "active slot must remain blue after failed remote deployment"
pass "failed production SSM deployment leaves production route and active slot unchanged"


# Production: marker update failure must restore central state and both production routes.
init
export MOCK_FAIL_COMMENT="synchronize Health Agent and active slot"
if DEPLOY_ENVIRONMENT=production bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/production/app/env"; then
  fail "production should fail when active-slot marker update fails"
fi
unset MOCK_FAIL_COMMENT
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-blue
[[ "$(active)" == blue ]] || fail "active slot SSM must be restored after marker failure"
pass "marker update failure restores SSM state and production routing"

# Staging: candidate target health timeout must not alter staging or production routing.
init
export MOCK_UNHEALTHY_TG="tg-public-green"
if DEPLOY_ENVIRONMENT=staging ALB_HEALTH_TIMEOUT_SECONDS=1 bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/staging/app/env"; then
  fail "staging should fail when candidate target group never becomes healthy"
fi
unset MOCK_UNHEALTHY_TG
assert_forward "$PUBLIC_STAGING_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_STAGING_RULE_ARN" tg-internal-blue
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-blue
[[ "$(active)" == blue ]] || fail "active slot must remain blue after staging health timeout"
pass "staging target-health timeout leaves all listener routes unchanged"

# Production: Internal candidate target health timeout must not switch production routing.
init
export MOCK_UNHEALTHY_TG="tg-internal-green"
if DEPLOY_ENVIRONMENT=production ALB_HEALTH_TIMEOUT_SECONDS=1 bash "$DEPLOY" "$IMAGE_REF" "$SSM_PARAMETER_ROOT/production/app/env"; then
  fail "production should fail when Internal candidate target group never becomes healthy"
fi
unset MOCK_UNHEALTHY_TG
assert_forward "$PUBLIC_PRODUCTION_RULE_ARN" tg-public-blue
assert_forward "$INTERNAL_PRODUCTION_RULE_ARN" tg-internal-blue
assert_maintenance "$PUBLIC_STAGING_RULE_ARN"
assert_maintenance "$INTERNAL_STAGING_RULE_ARN"
[[ "$(active)" == blue ]] || fail "active slot must remain blue after production health timeout"
pass "production Internal target-health timeout prevents promotion"

echo "All deployment orchestration simulations passed."
