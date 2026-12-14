# Terraform entry points

This repository contains two Terraform layers:

1. `terraform/` — a focused ASG starter configuration that consumes an existing Launch Template, private subnet IDs and dedicated Health Target Group ARN. It is useful for reviewing the ASG contract in isolation.
2. `providers/aws/ec2-container-platform/terraform/` — the complete reusable platform implementation, including Terraform modules, separate new-VPC and existing-VPC examples, and the composed platform stack.

For the complete platform, start with:
- [Terraform examples](../providers/aws/ec2-container-platform/terraform/examples/README.md)
- [New VPC validation mode](../providers/aws/ec2-container-platform/terraform/examples/new-vpc/README.md)
- [Existing VPC customer mode](../providers/aws/ec2-container-platform/terraform/examples/existing-vpc/README.md)
- [Composed platform stack](../providers/aws/ec2-container-platform/terraform/stacks/ec2-container-platform/README.md)
- [Network ownership rules](../providers/aws/ec2-container-platform/terraform/NETWORK_OWNERSHIP.md)

## ASG-only starter contract

The focused starter manages the ASG only. It does not create the VPC, subnets, Public or Internal ALBs, listener rules, application Target Groups, Launch Template, IAM roles, Health Agent or application secrets.

The platform has four application Target Groups (Public Blue/Green and Internal Blue/Green) plus one dedicated Health Target Group. Only the dedicated Health Target Group is attached to the ASG. Application Target Groups are managed separately by bootstrap and deployment operations.

The default capacity values are zero to avoid accidentally launching instances when someone initializes or plans the starter configuration. Set values deliberately for a real environment.

## State and apply safety

- Keep new-VPC validation and existing-VPC customer modes in separate Terraform roots and state.
- Use an approved S3 backend with native state locking where configured.
- Do not commit state, plan files, private keys, real tfvars or credentials.
- Review the full plan, including replacements, destruction, IAM, public exposure, network changes and cost, before applying.
- Importing customer-owned resources requires explicit ownership, state and change-management review.
