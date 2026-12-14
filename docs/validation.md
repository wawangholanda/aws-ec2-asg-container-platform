# Validation Guide

## Local shell regression tests

Requirements: Bash, jq, find, and ShellCheck for the complete CI check. The CI image installs GNU coreutils for null-delimited sorting.

```bash
bash tests/aws-ec2-container-platform/run-shell-validation.sh
```

The suite checks:
- Bash syntax for the test scripts and vendored CI/CD shell assets.
- Safe deployment defaults and generic approval rules in the GitLab template.
- Paired Public/Internal ALB routing behavior with a mocked AWS CLI.
- Deployment orchestration, candidate health failures, rollback and state restoration.
- Capacity safety gates for Target Tracking scale-in, scheduled scaling, AMI refresh and instance-type refresh.

The tests use mocked AWS CLI responses. They do not require AWS credentials and do not create or modify AWS resources.

## Terraform validation

Run from the repository root:

```bash
terraform fmt -check -recursive
terraform -chdir=terraform init -backend=false -input=false
terraform -chdir=terraform validate

terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/new-vpc init -backend=false -input=false
terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/new-vpc validate

terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/existing-vpc init -backend=false -input=false
terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/existing-vpc validate

terraform -chdir=providers/aws/ec2-container-platform/terraform/stacks/ec2-container-platform init -backend=false -input=false
terraform -chdir=providers/aws/ec2-container-platform/terraform/stacks/ec2-container-platform validate
```

The validation pipeline uses Terraform 1.15.8 and disables the backend during initialization. No Terraform apply is performed. The new-VPC and existing-VPC examples must be reviewed independently because their network ownership and lifecycle are different.

## Packer validation

The root validation pipeline has a separate Packer static-validation job. It installs Packer 1.16.3, verifies the downloaded binary checksum, runs `packer init`, `packer fmt -check` and `packer validate` with non-secret placeholder inputs. The application pipeline's AMI job uses the same pinned Packer version and builds/inspects an AMI only when the protected AWS deployment gates permit it. An actual build consumes AWS resources and requires explicit authorization.

## GitLab CI Lint

Run GitLab CI Lint against:
1. The exact release-tagged remote include.
2. The consuming application's `.gitlab-ci.yml`.
3. The merged configuration after application variables and test jobs are included.

A passing YAML parser or local mock test is not a substitute for GitLab CI Lint.

## Evidence

Capture genuine results after execution:
- Terraform fmt/init/validate logs for each root.
- Shell mock test output.
- GitLab CI Lint result and pipeline overview.
- Sanitized job logs for a successful offline validation run.
- AWS console or CloudTrail evidence only after an authorized live test.

Do not fabricate screenshots or label mock results as AWS deployment evidence.

## What static and mock validation cannot prove

- IAM policy behavior and GitLab OIDC federation in the target account.
- SSM connectivity, permissions, and document execution on real EC2 instances.
- Packer networking, AMI boot behavior, architecture compatibility and cleanup in AWS.
- Dedicated Health Target Group readiness and ASG replacement behavior.
- Actual Public/Internal ALB listener promotion and rollback in AWS.
- ASG termination draining, Lambda lifecycle-hook behavior, scale-out and scale-in under load.
- Production availability, security, cost or performance objectives.

Those require an explicitly authorized AWS test account, a reviewed Terraform plan, a cost/cleanup plan and a controlled canary.
