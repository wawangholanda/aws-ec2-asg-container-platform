# EC2 Container Platform Terraform stack

This stack composes the reusable network, security group, target group, ALB, IAM, launch template, ASG, SSM parameter and lifecycle-draining modules into a platform deployment.

## Network ownership modes

Use the separate examples before applying this stack:

- `examples/new-vpc`: creates an isolated VPC and supporting networking for repeatable validation. Use a dedicated state and a documented cleanup plan.
- `examples/existing-vpc`: consumes customer-supplied VPC/subnet/network identifiers. Customer VPC, subnets, route tables and gateways remain externally owned unless an explicit import/ownership change is approved.

Never share Terraform state between the two modes. Do not use the disposable validation VPC as a production default.

## Before apply

1. Review the module inputs and example variable files.
2. Configure the approved S3 backend and native S3 lockfile behavior in the environment-specific backend configuration.
3. Supply real environment values through an untracked tfvars file or approved variable injection.
4. Run the existing-VPC preflight when consuming customer networking.
5. Review the complete plan for replacements, destruction, public exposure, IAM, logging/KMS cost and network reachability.
6. Apply only after the exact plan is approved.

The stack does not authorize a deployment by itself. Application rollout and ASG administration remain controlled by the GitLab pipeline and its explicit approval/readiness gates.
