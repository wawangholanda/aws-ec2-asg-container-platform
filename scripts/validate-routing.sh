#!/usr/bin/env bash
set -euo pipefail

# This helper validates expected routing inputs only.
# It does not call AWS APIs or modify ALB listener rules.

: "${ACTIVE_SLOT:?Set ACTIVE_SLOT to blue or green}"
: "${CANDIDATE_SLOT:?Set CANDIDATE_SLOT to blue or green}"

case "$ACTIVE_SLOT" in
  blue|green) ;;
  *) echo "ACTIVE_SLOT must be blue or green." >&2; exit 1 ;;
esac

case "$CANDIDATE_SLOT" in
  blue|green) ;;
  *) echo "CANDIDATE_SLOT must be blue or green." >&2; exit 1 ;;
esac

if [[ "$ACTIVE_SLOT" == "$CANDIDATE_SLOT" ]]; then
  echo "Active and candidate slots must be different." >&2
  exit 1
fi

echo "Routing inputs are valid: active=$ACTIVE_SLOT candidate=$CANDIDATE_SLOT"
