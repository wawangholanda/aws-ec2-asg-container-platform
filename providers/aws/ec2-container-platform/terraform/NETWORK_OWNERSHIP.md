# Network ownership and deployment modes

## Isolated validation: new VPC

Create a dedicated disposable VPC with Terraform for proposal validation, regression testing and repeatable infrastructure experiments. The test environment must have its own state, CIDR plan, budget and cleanup procedure.

## Customer production: existing VPC

Customer implementation should consume the customer's existing VPC and approved network resources where appropriate. The customer retains ownership of VPCs, subnets, route tables, internet/NAT gateways and existing shared network services unless a separate scope explicitly transfers ownership.

Before planning, validate:
- VPC and subnet IDs, CIDRs and Availability Zone coverage.
- Route reachability for ALB, EC2, SSM, registry and required AWS endpoints.
- Security-group boundaries and permitted egress.
- Endpoint strategy for Systems Manager and other required services.
- Existing resource ownership and Terraform state boundaries.
- Flow Logs, encryption, audit and cost requirements.

Importing an existing resource is a deliberate state-management operation. Review the import address, ownership, drift and plan before applying. Do not use Terraform to recreate, replace or destroy customer network resources as an incidental effect of adopting the platform.

## Separation requirements

Keep new-VPC and existing-VPC modes in separate Terraform roots and state files. Evidence from a disposable VPC does not authorize changes to a customer's VPC. Reuse platform modules where practical, but keep network inputs, ownership, state and lifecycle distinct.
