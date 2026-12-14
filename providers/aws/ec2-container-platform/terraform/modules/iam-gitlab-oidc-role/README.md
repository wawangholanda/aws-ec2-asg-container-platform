# IAM role for GitLab CI OIDC

Creates a role trusted by one separately managed GitLab OIDC provider. The trust policy requires an exact audience and one of the explicitly supplied exact `sub` values.

## Security contract

- Use `audience = "sts.amazonaws.com"`.
- Supply exact GitLab Self-Managed subject claims. Wildcards are rejected.
- Create separate roles for separate trust boundaries (for example, validation, AMI build, and deployment).
- This module creates trust-only roles; it cannot attach inline permissions.
- Attach workload permissions separately through reviewed, narrowly scoped policies.
- Federated sessions are capped at 3600 seconds.
- Do not put account IDs, project paths, role ARNs, or environment-specific permissions in shared module defaults.

For GitLab Self-Managed, AWS condition-key support is narrower than GitLab.com: use the `sub` claim for project/ref restriction and verify the exact claim emitted by the instance before deployment.

This module only defines Terraform resources. It does not create or modify AWS resources until a separately authorized Terraform apply is run.
