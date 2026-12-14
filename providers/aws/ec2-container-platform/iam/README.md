# IAM policy references

This directory contains reference IAM policies and federation guidance for the EC2 container platform.

- `policies/`: example permissions policies for GitLab runner operations, AMI building, and EC2 runtime parameter reads. Treat these as templates, not attach-ready policies. Replace example service/ASG identifiers during the later AWS integration and review every wildcard against the relevant AWS service authorization model.
- `GITLAB-OIDC.md`: GitLab Self-Managed OIDC network requirements, role design, and activation checks.
- `IAM-POLICY-REVIEW.md`: findings and remediation plan for the four reference JSON policies.

The reusable Terraform modules for registering the OIDC issuer and creating exact-subject GitLab CI roles live under `terraform/modules/iam-oidc-provider` and `terraform/modules/iam-gitlab-oidc-role`.

Do not use a shared broad runner instance role as a substitute for per-job federation. Prefer short-lived credentials and separate roles for validation, AMI building, and deployment. No real AWS account, service path, project path, or role ARN belongs in these generic examples.
