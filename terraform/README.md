# Terraform

This directory contains a focused Terraform starting point for the EC2 Auto Scaling Group. It consumes an existing Launch Template, private subnet IDs, and the dedicated ASG health Target Group ARN.

## Scope

This configuration manages the ASG only. It does not create the VPC, subnets, Public or Internal ALBs, listener rules, application Target Groups, Launch Template, IAM roles, Health Agent, or application secrets.

The reference architecture has five Target Groups:

| Target Group | Purpose | Attached to ASG |
|---|---|---:|
| Public Blue | Public application traffic for the Blue slot | No |
| Public Green | Public application traffic for the Green slot | No |
| Internal Blue | Internal application traffic for the Blue slot | No |
| Internal Green | Internal application traffic for the Green slot | No |
| Dedicated Health | ASG ELB health evaluation | Yes |

Only the dedicated Health Target Group is attached to the ASG. Application Target Groups are registered and deregistered by the deployment/instance bootstrap mechanisms. This prevents an inactive Blue/Green slot from making an otherwise healthy EC2 instance fail ASG health evaluation.

## Deployment modes

- **Validation:** create an isolated test VPC and supporting resources in a separate Terraform stack, then pass the resulting subnet, Launch Template, and health Target Group identifiers to this configuration.
- **Customer production:** use approved resources from the customer's existing VPC. Importing existing resources into Terraform is an explicit state-management decision, not an automatic step.

## Before planning

1. Set the AWS region and environment-specific variables.
2. Confirm the Launch Template exists and is suitable for the application.
3. Confirm the dedicated Health Target Group belongs to the intended VPC and reaches the instance health endpoint.
4. Confirm subnet placement, routing, and security-group rules.
5. Review the Terraform plan before any apply.

The default capacity values are zero to avoid accidentally launching instances when someone initializes or plans the starter configuration. Set appropriate values deliberately for a real environment.

Terraform state and tfvars files containing sensitive values must not be committed.
