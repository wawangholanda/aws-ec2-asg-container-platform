#!/usr/bin/env bash
# Mock-only tests for the shared ALB routing helper. No AWS credentials/network required.
# Keep this suite triggered when the shared implementation changes.
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CICD_ROOT="${PLATFORM_CICD_ROOT:-$WORKSPACE_ROOT}"
HELPER="$CICD_ROOT/templates/aws-ec2-container-platform/scripts/alb-routing.sh"
[[ -x "$HELPER" ]] || { echo "ERROR: shared ALB helper not found: $HELPER" >&2; exit 1; }
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export MOCK_STATE="$TMP/state" MOCK_LOG="$TMP/log"
mkdir -p "$MOCK_STATE"
# Replace mock with a parser that preserves the elbv2 subcommand.
cat > "$TMP/aws" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
service="$1"; sub="$2"; shift 2
rule=""; actions=""
while (($#)); do
  case "$1" in
    --rule-arn|--rule-arns) rule="$2"; shift 2 ;;
    --actions) actions="$2"; shift 2 ;;
    *) shift ;;
  esac
done
safe="$(printf '%s' "$rule" | tr '/:' '__')"
if [[ "$service/$sub" != "elbv2/describe-rules" && "$service/$sub" != "elbv2/modify-rule" ]]; then
  echo "Unexpected mock AWS command: $service/$sub" >&2; exit 90
fi
if [[ "$sub" == describe-rules ]]; then
  jq -cn --arg arn "$rule" --slurpfile a "$MOCK_STATE/$safe.json" '{Rules:[{RuleArn:$arn,Actions:$a[0]}]}'
  exit 0
fi
printf '%s %s\n' "$rule" "$actions" >> "$MOCK_LOG"
if [[ "${MOCK_FAIL_RULE:-}" == "$rule" && ! -f "$MOCK_STATE/fail-once" ]]; then
  touch "$MOCK_STATE/fail-once"
  echo "injected failure for $rule" >&2
  exit 42
fi
printf '%s\n' "$actions" | jq . > "$MOCK_STATE/$safe.json"
MOCK
chmod +x "$TMP/aws"
export PATH="$TMP:$PATH" AWS_REGION="ap-southeast-3"
PUBLIC="arn:aws:elasticloadbalancing:region:acct:listener-rule/app/public/one"
INTERNAL="arn:aws:elasticloadbalancing:region:acct:listener-rule/app/internal/two"
init_rules() {
  rm -f "$MOCK_STATE"/*.json "$MOCK_STATE"/fail-once "$MOCK_LOG"
  safe="$(printf '%s' "$PUBLIC" | tr '/:' '__')"
  jq -cn --arg tg tg-public-blue '[{Type:"forward",TargetGroupArn:$tg}]' > "$MOCK_STATE/$safe.json"
  safe="$(printf '%s' "$INTERNAL" | tr '/:' '__')"
  jq -cn --arg tg tg-internal-blue '[{Type:"forward",TargetGroupArn:$tg}]' > "$MOCK_STATE/$safe.json"
}
actions_for() {
  local arn="$1" safe
  safe="$(printf '%s' "$arn" | tr '/:' '__')"
  cat "$MOCK_STATE/$safe.json"
}
assert_forward() {
  local arn="$1" expected="$2"
  actions_for "$arn" | jq -e --arg tg "$expected" '
    [ .[]
      | select(type == "object" and .Type == "forward")
      | if .TargetGroupArn != null
        then [{TargetGroupArn: .TargetGroupArn, Weight: 1}]
        else (.ForwardConfig.TargetGroups // [])
        end
    ]
    | flatten
    | any(.[]; .TargetGroupArn == $tg and ((.Weight // 1) > 0))
  ' >/dev/null
}
pass() { printf 'PASS: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

init_rules
bash "$HELPER" forward-pair "$PUBLIC" "$INTERNAL" tg-public-green tg-internal-green tg-public-blue tg-internal-blue
if ! assert_forward "$PUBLIC" tg-public-green || ! assert_forward "$INTERNAL" tg-internal-green; then fail "successful pair switch"; fi
pass "successful paired forward"

init_rules
export MOCK_FAIL_RULE="$INTERNAL"
if bash "$HELPER" forward-pair "$PUBLIC" "$INTERNAL" tg-public-green tg-internal-green tg-public-blue tg-internal-blue; then
  fail "internal failure should fail command"
fi
unset MOCK_FAIL_RULE
if ! assert_forward "$PUBLIC" tg-public-blue || ! assert_forward "$INTERNAL" tg-internal-blue; then fail "rollback after Internal failure"; fi
pass "Internal failure rolls both rules back"

init_rules
export MOCK_FAIL_RULE="$PUBLIC"
if bash "$HELPER" forward-pair "$PUBLIC" "$INTERNAL" tg-public-green tg-internal-green tg-public-blue tg-internal-blue; then
  fail "Public failure should fail command"
fi
unset MOCK_FAIL_RULE
[[ "$(wc -l < "$MOCK_LOG")" -eq 1 ]] || fail "Only the failed Public update should be attempted"
! grep -q "$INTERNAL" "$MOCK_LOG" || fail "Internal update must not be attempted after Public failure"
if ! assert_forward "$PUBLIC" tg-public-blue || ! assert_forward "$INTERNAL" tg-internal-blue; then fail "Public failure leaves routes unchanged"; fi
pass "Public failure prevents Internal update"

init_rules
export MOCK_FAIL_RULE="$INTERNAL"
if bash "$HELPER" maintenance-pair "$PUBLIC" "$INTERNAL"; then
  fail "Internal maintenance failure should fail command"
fi
unset MOCK_FAIL_RULE
if ! assert_forward "$PUBLIC" tg-public-blue || ! assert_forward "$INTERNAL" tg-internal-blue; then fail "Public maintenance action restored"; fi
pass "Internal maintenance failure restores Public rule"

echo "All alb-routing mock tests passed."
