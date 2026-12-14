#!/usr/bin/env bash
# AWS adapter: validate an operator-selected Graviton instance type against
# the requested category and the live EC2 catalog, then run the guarded ASG rollout.
set -Eeuo pipefail

: "${AWS_REGION:?Set AWS_REGION}"
: "${SERVICE_NAME:?Set SERVICE_NAME}"
: "${GPU_RUNTIME_READY:=false}"
: "${TARGET_INSTANCE_TYPE:?Select an instance type in the manual job inputs}"
: "${ASG_INSTANCE_WARMUP_SECONDS:=300}"
: "${ASG_MIN_HEALTHY_PERCENTAGE:=100}"
: "${ASG_MAX_HEALTHY_PERCENTAGE:=110}"
: "${ASG_REFRESH_TIMEOUT_SECONDS:=7200}"
: "${ASG_REFRESH_POLL_SECONDS:=30}"

[[ "$TARGET_INSTANCE_TYPE" =~ ^[a-z0-9][a-z0-9.-]*$ ]] || {
  echo "ERROR: Invalid instance type '$TARGET_INSTANCE_TYPE'." >&2
  exit 1
}

case "${CI_JOB_NAME:-}" in
  change_instance_type|admin_asg_action)
    FAMILY_REGEX='^(t4g|m[0-9]+g[a-z]*|c[0-9]+g[a-z]*|hpc[0-9]+g[a-z]*|r[0-9]+g[a-z]*|x2gd|i[0-9]+g[a-z]*|im4gn|is4gen|g[0-9]+g[a-z]*)\.'
    ;;
  change_general_purpose) FAMILY_REGEX='^(t4g|m[0-9]+g[a-z]*)\.' ;;
  change_compute_optimized) FAMILY_REGEX='^(c[0-9]+g[a-z]*|hpc[0-9]+g[a-z]*)\.' ;;
  change_memory_optimized) FAMILY_REGEX='^(r[0-9]+g[a-z]*|x2gd)\.' ;;
  change_storage_optimized) FAMILY_REGEX='^(i[0-9]+g[a-z]*|im4gn|is4gen)\.' ;;
  change_accelerated_computing) FAMILY_REGEX='^g[0-9]+g[a-z]*\.' ;;
  *) echo "ERROR: Unknown instance-type job category: ${CI_JOB_NAME:-unset}" >&2; exit 1 ;;
esac

[[ "$TARGET_INSTANCE_TYPE" =~ $FAMILY_REGEX ]] || {
  echo "ERROR: $TARGET_INSTANCE_TYPE does not belong to the category for job ${CI_JOB_NAME}." >&2
  exit 1
}

INSTANCE_INFO="$(aws ec2 describe-instance-types --region "$AWS_REGION" --instance-types "$TARGET_INSTANCE_TYPE" --output json)"
[[ "$(jq '.InstanceTypes | length' <<<"$INSTANCE_INFO")" == "1" ]] || {
  echo "ERROR: $TARGET_INSTANCE_TYPE is not available in the EC2 catalog for $AWS_REGION." >&2
  exit 1
}
jq -e '.InstanceTypes[0].ProcessorInfo.SupportedArchitectures | index("arm64") != null' <<<"$INSTANCE_INFO" >/dev/null || {
  echo "ERROR: $TARGET_INSTANCE_TYPE does not support ARM64." >&2
  exit 1
}

CPU="$(jq -r '.InstanceTypes[0].VCpuInfo.DefaultVCpus' <<<"$INSTANCE_INFO")"
RAM_MIB="$(jq -r '.InstanceTypes[0].MemoryInfo.SizeInMiB' <<<"$INSTANCE_INFO")"
NETWORK="$(jq -r '.InstanceTypes[0].NetworkInfo.NetworkPerformance // "Unknown"' <<<"$INSTANCE_INFO")"
printf 'Selected %s: %s vCPU, %.1f GiB RAM, network %s (AWS catalog).\n' \
  "$TARGET_INSTANCE_TYPE" "$CPU" "$(awk -v m="$RAM_MIB" 'BEGIN {print m/1024}')" "$NETWORK"

if [[ "$TARGET_INSTANCE_TYPE" == g5g.* && "$GPU_RUNTIME_READY" != "true" ]]; then
  echo "ERROR: Accelerated instances require a runtime AMI with validated NVIDIA/T4G drivers. Set GPU_RUNTIME_READY=true only after that AMI has been tested." >&2
  exit 1
fi

export TARGET_INSTANCE_TYPE
bash cicd/scripts/change-instance-type.sh
