#!/usr/bin/env bash
# Run repository shell syntax, optional ShellCheck, and AWS-mock tests.
set -Eeuo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKSPACE_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
CICD_ROOT="${PLATFORM_CICD_ROOT:-$WORKSPACE_ROOT}"
export PLATFORM_CICD_ROOT="$CICD_ROOT"
cd "$SCRIPT_DIR"

GITLAB_TEMPLATE="$CICD_ROOT/templates/gitlab/ec2-container-platform.yml"
for required_default in \
  'ENABLE_AWS_DEPLOYMENT: "false"' \
  'AWS_DEPLOYMENT_APPROVAL: ""' \
  'ASG_BOOTSTRAP_RECONCILIATION_READY: "false"' \
  'TARGET_TRACKING_DISABLE_SCALE_IN: "true"' \
  'ASG_SCALE_IN_DRAINING_READY: "false"' \
  'RUN_DATABASE_MIGRATIONS: "false"' \
  'PLATFORM_RUNNER_TAG: "deployment-runner"'; do
  grep -Fq "$required_default" "$GITLAB_TEMPLATE" || {
    echo "ERROR: missing safe GitLab template default: $required_default" >&2
    exit 1
  }
done

while IFS= read -r deployment_rule; do
  [[ "$deployment_rule" == *'AWS_DEPLOYMENT_APPROVAL == "CONFIRM-AWS-DEPLOYMENT"'* ]] || {
    echo "ERROR: an AWS-enabled GitLab rule is missing the explicit generic AWS approval token: $deployment_rule" >&2
    exit 1
  }
done < <(grep -F "\$ENABLE_AWS_DEPLOYMENT" "$GITLAB_TEMPLATE" | grep -F 'if:')

[[ -d "$CICD_ROOT/templates/aws-ec2-container-platform/scripts" ]] || {
  echo "ERROR: the vendored CI/CD assets are missing from this repository." >&2
  exit 1
}

require() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "ERROR: required command not found: $1" >&2
    exit 1
  }
}

require bash
require find
require jq

mapfile -d '' scripts < <(find "$SCRIPT_DIR" -type f -name '*.sh' -print0 | sort -z)
(("${#scripts[@]}" > 0)) || {
  echo "ERROR: no Bash scripts found." >&2
  exit 1
}

echo "Checking Bash syntax for ${#scripts[@]} scripts..."
for script in "${scripts[@]}"; do
  bash -n "$script"
  printf 'PASS syntax: %s\n' "$script"
done

mapfile -d '' cicd_scripts < <(find "$CICD_ROOT/templates/aws-ec2-container-platform/scripts" -type f -name '*.sh' -print0 | sort -z)
for script in "${cicd_scripts[@]}"; do
  bash -n "$script"
done

if command -v shellcheck >/dev/null 2>&1; then
  echo "Running ShellCheck..."
  shellcheck "${scripts[@]}" "${cicd_scripts[@]}"
else
  echo "WARNING: ShellCheck is not installed; static lint was skipped." >&2
fi

echo "Running ALB routing mock tests..."
bash "$SCRIPT_DIR/alb-routing-mock.sh"

echo "Running deployment orchestration mock tests..."
bash "$SCRIPT_DIR/deployment-orchestrator-mock.sh"

echo "Running capacity safety mock tests..."
bash "$SCRIPT_DIR/capacity-safety-mock.sh"

echo "All available shell validation checks passed."
