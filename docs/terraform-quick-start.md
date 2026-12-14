# Terraform Quick Start

This guide helps you choose the right Terraform root. The detailed inputs, ownership contract, backend setup, preflight commands, and resource notes are maintained in each example's README.

## Choose a deployment mode

| Mode | Use it for | Network ownership |
|---|---|---|
| [New VPC](../providers/aws/ec2-container-platform/terraform/examples/new-vpc/README.md) | Isolated testing, validation, and proposal demonstrations | Terraform creates and manages the dedicated test VPC |
| [Existing VPC](../providers/aws/ec2-container-platform/terraform/examples/existing-vpc/README.md) | Customer implementation in an established AWS environment | Customer retains ownership of the VPC and shared network |

Do not use the new-VPC state as the starting state for a customer deployment. The two modes are intentionally separate.

## Typical workflow

1. Clone the platform repository and enter the selected example directory.
2. Review the example README, `terraform.tfvars.example`, and `backend.hcl.example`.
3. Run the example's preflight check with the intended region/network inputs.
4. Configure a dedicated S3 backend key for that environment.
5. Create an untracked `terraform.tfvars` from the example file and set approved values.
6. Run `terraform fmt`, `terraform validate`, and `terraform plan`.
7. Review the complete plan, ownership boundary, and estimated AWS charges.
8. Apply only after the plan and change are explicitly approved.
9. Configure the required SecureString parameters and connect the environment to its GitLab CI/CD consumer.

## Existing VPC: review especially carefully

The existing-VPC example uses supplied VPC and subnet IDs. It is designed to create platform-layer resources without taking ownership of shared customer networking. Before applying, verify that the plan does not propose changes to the VPC, subnets, route tables, gateways, or other customer-owned shared resources.

The example's read-only preflight verifies subnet ownership and Availability Zone spread. It does not prove route-table correctness, internet egress, NAT availability, DNS behavior, or endpoint reachability; those need a separate network review.

## Cost and safety

The examples can create billable resources, including load balancers and (for the new-VPC mode) NAT Gateway resources. Review current AWS pricing for the selected region and destroy disposable test resources when they are no longer needed.

Never commit real `terraform.tfvars`, state files, plan files, credentials, or customer-specific identifiers. Read the full [validation guide](validation.md) and the relevant example README before running `terraform apply`.
