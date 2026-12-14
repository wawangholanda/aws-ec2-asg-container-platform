# Validation Guide

## What is validated in this repository

The current validation pipeline checks Terraform formatting and static configuration validity, then tests the Blue/Green active/candidate input guard. These checks do not contact AWS and do not prove that the architecture has been deployed.

## Local Terraform checks

Run from the repository root:

```bash
bash scripts/terraform-check.sh
```

The script runs:
1. `terraform fmt -check -recursive`
2. `terraform init -backend=false -input=false`
3. `terraform validate`

The backend is disabled during initialization. No AWS resources are created or changed.

## Local routing-input checks

Valid candidate pair:

```bash
ACTIVE_SLOT=blue CANDIDATE_SLOT=green bash scripts/validate-routing.sh
```

Reverse pair:

```bash
ACTIVE_SLOT=green CANDIDATE_SLOT=blue ./scripts/validate-routing.sh
```

Invalid same-slot pair (expected to fail):

```bash
ACTIVE_SLOT=blue CANDIDATE_SLOT=blue ./scripts/validate-routing.sh
```

Invalid slot name (expected to fail):

```bash
ACTIVE_SLOT=blue CANDIDATE_SLOT=yellow ./scripts/validate-routing.sh
```

These tests validate input constraints only. They do not inspect or change ALB listener rules.

## Evidence collection

After running the checks, save genuine outputs and screenshots in the matching `evidence/` subdirectory:

- Terraform: terminal output for fmt, init, and validate.
- Routing: terminal output for valid and expected-failure cases.
- Pipeline: GitLab pipeline overview and job logs from an actual successful run.
- Screenshots: selected, sanitized visuals suitable for the portfolio or LinkedIn post.

Use filenames that include the check and date, for example `terraform-validate-YYYY-MM-DD.png`. Do not add screenshots from an unrun test, fabricated AWS console screens, credentials, account IDs, or customer data.

## What this validation does not prove

- AWS resources were provisioned successfully.
- EC2 instances joined an Auto Scaling Group.
- ALB target health or listener promotion works in AWS.
- Container deployment, scaling behavior, or rollback works end to end.
- Production availability, security, or performance objectives have been met.

Those require a separate AWS implementation and environment-level test plan.
