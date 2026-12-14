# Project Documentation

Welcome. This is the starting point for understanding, using, and validating the AWS EC2 Auto Scaling Container Platform.

## Start here

| Goal | Guide |
|---|---|
| Understand the platform design | [Architecture](architecture.md) |
| Run Terraform in an isolated test network | [New-VPC example](../providers/aws/ec2-container-platform/terraform/examples/new-vpc/README.md) |
| Deploy platform resources into a customer-owned network | [Existing-VPC example](../providers/aws/ec2-container-platform/terraform/examples/existing-vpc/README.md) |
| Choose a Terraform deployment mode | [Terraform walkthrough](terraform-quick-start.md) |
| Reuse the GitLab pipeline in an application repository | [Consumer quick start](consumer-quick-start.md) |
| Understand release promotion and rollback | [Blue/Green deployment](blue-green-deployment.md) |
| Understand pipeline stages and deployment gates | [GitLab CI/CD workflow](ci-cd-workflow.md) |
| Run checks and understand validation limits | [Validation guide](validation.md) |
| Trace vendored components to their maintained sources | [Source map and update process](source-map.md) |

## Important boundaries

- Use **new VPC** for isolated testing and proposal validation.
- Use **existing VPC** when implementing in a customer environment, with network ownership and change scope explicitly agreed.
- Keep the Terraform state for each deployment mode, customer, and environment separate.
- Application repositories consume the GitLab template; infrastructure provisioning remains an infrastructure/environment responsibility.
- Keep deployment disabled until OIDC, IAM, SSM, AMI bootstrap, health checks, and rollback have passed the required live tests.
- Static validation and AWS-mocked tests do not constitute proof of a live AWS deployment.

For a quick overview and first steps, return to the [repository README](../README.md).
