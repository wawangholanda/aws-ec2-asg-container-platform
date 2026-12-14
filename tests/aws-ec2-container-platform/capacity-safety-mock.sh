#!/usr/bin/env bash
# Verify capacity-changing helpers fail closed before scale-in draining is ready.
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CICD_ROOT="${PLATFORM_CICD_ROOT:-$(cd "$ROOT/../.." && pwd)}"
[[ -d "$CICD_ROOT/templates/aws-ec2-container-platform/scripts" ]] || {
  echo "ERROR: PLATFORM_CICD_ROOT must point to the vendored platform asset directory in this repository." >&2
  exit 1
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
export MOCK_AWS_LOG="$TMP/aws.log"
: > "$MOCK_AWS_LOG"

cat > "$TMP/bin/aws" <<'MOCK'
#!/usr/bin/env bash
set -Eeuo pipefail
printf '%s\n' "$*" >> "$MOCK_AWS_LOG"
case "$1/$2" in
  ssm/get-parameter)
    printf 'sample-asg\n'
    ;;
  autoscaling/describe-auto-scaling-groups)
    cat <<'JSON'
{"AutoScalingGroups":[{"MinSize":1,"DesiredCapacity":1,"MaxSize":2}]}
JSON
    ;;
  autoscaling/describe-scheduled-actions)
    printf '0\n'
    ;;
  autoscaling/put-scaling-policy)
    config=''
    while (($#)); do
      if [[ "$1" == --target-tracking-configuration ]]; then
        config="${2#file://}"
        break
      fi
      shift
    done
    [[ -n "$config" && -f "$config" ]]
    jq -e '.DisableScaleIn == true' "$config" >/dev/null
    printf '{"PolicyARN":"arn:aws:autoscaling:region:account:scalingPolicy:mock"}\n'
    ;;
  *)
    echo "Unexpected mocked AWS command: $*" >&2
    exit 90
    ;;
esac
MOCK
chmod +x "$TMP/bin/aws"
export PATH="$TMP/bin:$PATH"

pass() { printf 'PASS: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# Automatic target tracking must default to scale-out-only.
: > "$MOCK_AWS_LOG"
AWS_REGION=ap-southeast-3 SERVICE_NAME=sample-api TARGET_CPU_PERCENT=60 \
  env -u TARGET_TRACKING_DISABLE_SCALE_IN -u ASG_SCALE_IN_DRAINING_READY \
  bash "$CICD_ROOT/templates/aws-ec2-container-platform/scripts/configure-target-tracking.sh"
grep -q 'autoscaling put-scaling-policy' "$MOCK_AWS_LOG" || fail "target tracking policy was not configured"
pass "Target Tracking defaults DisableScaleIn=true"

# Explicitly enabling scale-in is rejected until the termination drain gate is approved.
: > "$MOCK_AWS_LOG"
if AWS_REGION=ap-southeast-3 SERVICE_NAME=sample-api TARGET_CPU_PERCENT=60 \
  TARGET_TRACKING_DISABLE_SCALE_IN=false ASG_SCALE_IN_DRAINING_READY=false \
  bash "$CICD_ROOT/templates/aws-ec2-container-platform/scripts/configure-target-tracking.sh" >/dev/null 2>&1; then
  fail "Target Tracking scale-in unexpectedly bypassed the drain gate"
fi
[[ ! -s "$MOCK_AWS_LOG" ]] || fail "AWS was called before the Target Tracking drain gate"
pass "Target Tracking scale-in is blocked without drain readiness"

# Scheduled actions can lower desired capacity, so create/update must remain gated.
: > "$MOCK_AWS_LOG"
if AWS_REGION=ap-southeast-3 SERVICE_NAME=sample-api SCHEDULE_ACTION=create \
  SCHEDULE_NAME=event_start SCHEDULE_RECURRENCE='0 8 * * 6' \
  SCHEDULE_MIN_CAPACITY=1 SCHEDULE_DESIRED_CAPACITY=2 \
  ASG_SCALE_IN_DRAINING_READY=false \
  bash "$CICD_ROOT/templates/aws-ec2-container-platform/scripts/configure-scheduled-scaling.sh" >/dev/null 2>&1; then
  fail "Scheduled scaling create unexpectedly bypassed the drain gate"
fi
grep -q 'autoscaling describe-scheduled-actions' "$MOCK_AWS_LOG" || fail "scheduled action preflight was not performed"
! grep -q 'autoscaling put-scheduled-update-group-action' "$MOCK_AWS_LOG" || fail "scheduled action was created without drain readiness"
pass "Scheduled scaling create/update is blocked without drain readiness"

# Both AMI and instance-type refreshes require the separate boot-reconciliation gate.
: > "$MOCK_AWS_LOG"
if AWS_REGION=ap-southeast-3 SERVICE_NAME=sample-api VALIDATED_AMI_ID=ami-0123456789abcdef0 \
  ASG_BOOTSTRAP_RECONCILIATION_READY=false \
  bash "$CICD_ROOT/templates/aws-ec2-container-platform/scripts/configure-asg.sh" >/dev/null 2>&1; then
  fail "AMI Instance Refresh unexpectedly bypassed boot reconciliation gate"
fi
[[ ! -s "$MOCK_AWS_LOG" ]] || fail "AWS was called before the AMI refresh readiness gate"

: > "$MOCK_AWS_LOG"
if AWS_REGION=ap-southeast-3 SERVICE_NAME=sample-api TARGET_INSTANCE_TYPE=t4g.small \
  ASG_BOOTSTRAP_RECONCILIATION_READY=false \
  bash "$CICD_ROOT/templates/aws-ec2-container-platform/scripts/change-instance-type.sh" >/dev/null 2>&1; then
  fail "Instance-type refresh unexpectedly bypassed boot reconciliation gate"
fi
[[ ! -s "$MOCK_AWS_LOG" ]] || fail "AWS was called before the instance-type refresh readiness gate"
pass "AMI and instance-type refreshes are blocked until boot reconciliation is approved"

echo "All capacity safety mock tests passed."
