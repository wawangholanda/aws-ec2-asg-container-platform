# Terraform

This directory contains the Terraform starting point for the EC2 container-platform reference.

## Current scope

The initial configuration manages an Auto Scaling Group using an existing Launch Template, subnet IDs, and target-group ARNs supplied as inputs. It does not create a VPC, ALBs, listeners, target groups, IAM roles, or application secrets.

This separation supports two deployment modes:

- **Validation**: create a dedicated test VPC and supporting resources in a separate Terraform stack, then pass the resulting IDs to this ASG configuration.
- **Customer production**: use approved resources from the customer's existing VPC. Importing existing resources into Terraform is an explicit state-management decision, not an automatic step.

## Before planning

1. Set the AWS region and environment-specific variables.
2. Confirm the Launch Template already exists and is suitable for the application.
3. Confirm the Blue, Green, and dedicated health-check target groups belong to the intended VPC.
4. Confirm subnet placement and security-group rules.
5. Review the Terraform plan and validate impact before any apply.

The default capacity values are zero to avoid accidentally launching instances when someone initializes or plans the starter configuration. Set appropriate values deliberately for a real environment.

Terraform state and tfvars files containing sensitive values must not be committed.
