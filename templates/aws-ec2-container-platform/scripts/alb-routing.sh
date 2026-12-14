#!/usr/bin/env bash
# Coordinated routing changes for the Public and Internal ALBs.
set -Eeuo pipefail

usage() {
  cat >&2 <<'USAGE'
Usage:
  alb-routing.sh forward-pair PUBLIC_RULE INTERNAL_RULE PUBLIC_NEW_TG INTERNAL_NEW_TG PUBLIC_OLD_TG INTERNAL_OLD_TG
  alb-routing.sh maintenance-pair PUBLIC_RULE INTERNAL_RULE [STATUS_CODE] [MESSAGE]
USAGE
  exit 2
}

[[ $# -ge 1 ]] || usage
ACTION="$1"
shift
: "${AWS_REGION:?AWS_REGION is required}"
command -v aws >/dev/null 2>&1 || { echo "ERROR: aws CLI is required." >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required." >&2; exit 1; }

forward_action() {
  local new_tg="$1" old_tg="$2"
  if [[ "$new_tg" == "$old_tg" ]]; then
    jq -cn --arg target "$new_tg" '[{Type:"forward",TargetGroupArn:$target}]'
  else
    jq -cn --arg new "$new_tg" --arg old "$old_tg" \
      '[{Type:"forward",ForwardConfig:{TargetGroups:[{TargetGroupArn:$new,Weight:100},{TargetGroupArn:$old,Weight:0}]}}]'
  fi
}

apply_forward() {
  local rule="$1" new_tg="$2" old_tg="$3" actions
  actions="$(forward_action "$new_tg" "$old_tg")"
  aws elbv2 modify-rule --region "$AWS_REGION" --rule-arn "$rule" --actions "$actions" >/dev/null
}

verify_forward() {
  local rule="$1" expected="$2" actual
  actual="$(aws elbv2 describe-rules --region "$AWS_REGION" --rule-arns "$rule" --output json)"
  jq -e --arg expected "$expected" '
    (.Rules[0].Actions // [])
    | map(if type == "string" then (try fromjson catch .) else . end)
    | flatten
    | any(.[];
        . as $action
        | (($action | type) == "object")
          and ($action.Type == "forward")
          and (if $action.TargetGroupArn != null
               then $action.TargetGroupArn == $expected
               else any($action.ForwardConfig.TargetGroups[]?;
                        .TargetGroupArn == $expected and ((.Weight // 1) > 0))
               end)
      )
  ' <<<"$actual" >/dev/null
}

rollback_pair() {
  local public_rule="$1" internal_rule="$2" public_old="$3" internal_old="$4"
  local failed=0
  apply_forward "$public_rule" "$public_old" "$public_old" || failed=1
  apply_forward "$internal_rule" "$internal_old" "$internal_old" || failed=1
  verify_forward "$public_rule" "$public_old" || failed=1
  verify_forward "$internal_rule" "$internal_old" || failed=1
  return "$failed"
}

case "$ACTION" in
  forward-pair)
    [[ $# -eq 6 ]] || usage
    PUBLIC_RULE="$1"; INTERNAL_RULE="$2"
    PUBLIC_NEW="$3"; INTERNAL_NEW="$4"
    PUBLIC_OLD="$5"; INTERNAL_OLD="$6"

    echo "Switching Public ALB production/staging rule to candidate target group."
    if ! apply_forward "$PUBLIC_RULE" "$PUBLIC_NEW" "$PUBLIC_OLD"; then
      echo "ERROR: Public ALB rule update failed; no Internal ALB update attempted." >&2
      exit 1
    fi

    echo "Switching Internal ALB rule to candidate target group."
    if ! apply_forward "$INTERNAL_RULE" "$INTERNAL_NEW" "$INTERNAL_OLD"; then
      echo "ERROR: Internal ALB update failed; rolling both rules back." >&2
      rollback_pair "$PUBLIC_RULE" "$INTERNAL_RULE" "$PUBLIC_OLD" "$INTERNAL_OLD" || \
        echo "CRITICAL: Automatic rollback was incomplete; inspect both ALB rules immediately." >&2
      exit 1
    fi

    if ! verify_forward "$PUBLIC_RULE" "$PUBLIC_NEW" || ! verify_forward "$INTERNAL_RULE" "$INTERNAL_NEW"; then
      echo "ERROR: ALB rule verification failed; rolling both rules back." >&2
      rollback_pair "$PUBLIC_RULE" "$INTERNAL_RULE" "$PUBLIC_OLD" "$INTERNAL_OLD" || \
        echo "CRITICAL: Automatic rollback was incomplete; inspect both ALB rules immediately." >&2
      exit 1
    fi
    echo "Both ALB rules now forward to their candidate target groups."
    ;;
  maintenance-pair)
    [[ $# -ge 2 && $# -le 4 ]] || usage
    PUBLIC_RULE="$1"; INTERNAL_RULE="$2"
    STATUS_CODE="${3:-503}"
    MESSAGE="${4:-Deployment in progress. Please retry shortly.}"
    [[ "$STATUS_CODE" =~ ^[45][0-9]{2}$ ]] || { echo "ERROR: maintenance status must be a 4xx or 5xx code." >&2; exit 2; }
    PUBLIC_BEFORE="$(aws elbv2 describe-rules --region "$AWS_REGION" --rule-arns "$PUBLIC_RULE" --output json | jq -c '.Rules[0].Actions')"
    INTERNAL_BEFORE="$(aws elbv2 describe-rules --region "$AWS_REGION" --rule-arns "$INTERNAL_RULE" --output json | jq -c '.Rules[0].Actions')"
    [[ "$PUBLIC_BEFORE" != "null" && "$INTERNAL_BEFORE" != "null" ]] || { echo "ERROR: Could not snapshot both staging rule actions." >&2; exit 1; }
    ACTIONS="$(jq -cn --arg code "$STATUS_CODE" --arg message "$MESSAGE" \
      '[{Type:"fixed-response",FixedResponseConfig:{StatusCode:$code,ContentType:"text/plain",MessageBody:$message}}]')"
    if ! aws elbv2 modify-rule --region "$AWS_REGION" --rule-arn "$PUBLIC_RULE" --actions "$ACTIONS" >/dev/null; then
      echo "ERROR: Public staging maintenance update failed." >&2
      exit 1
    fi
    if ! aws elbv2 modify-rule --region "$AWS_REGION" --rule-arn "$INTERNAL_RULE" --actions "$ACTIONS" >/dev/null; then
      echo "ERROR: Internal staging maintenance update failed; restoring Public rule." >&2
      aws elbv2 modify-rule --region "$AWS_REGION" --rule-arn "$PUBLIC_RULE" --actions "$PUBLIC_BEFORE" >/dev/null || \
        echo "CRITICAL: Could not restore Public staging rule; inspect it immediately." >&2
      exit 1
    fi
    echo "Both staging ALB rules now return maintenance response $STATUS_CODE."
    ;;
  *)
    usage
    ;;
esac
