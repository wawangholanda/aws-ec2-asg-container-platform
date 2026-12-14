#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="${ROOT_DIR}/terraform"

command -v terraform >/dev/null 2>&1 || {
  echo "ERROR: terraform is not installed or not in PATH." >&2
  exit 1
}

cd "$TF_DIR"

echo "==> terraform fmt check"
terraform fmt -check -recursive

echo "==> terraform init (backend disabled)"
terraform init -backend=false -input=false

echo "==> terraform validate"
terraform validate

echo "Terraform static validation completed."
echo "This script does not create or modify AWS resources."
