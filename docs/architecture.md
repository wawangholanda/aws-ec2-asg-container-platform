# Platform Architecture

## 1. Purpose

This document describes a startup-oriented reference architecture on AWS using EC2 Auto Scaling Groups (ASG), Application Load Balancers (ALB), Docker, Terraform, and GitLab CI/CD.

The baseline avoids Kubernetes by default. It targets workloads that need repeatable deployments, horizontal scaling, and controlled releases without the operational overhead of EKS.

## 2. Logical components

- **Public ALB**: receives internet-facing application traffic.
- **Internal ALB**: provides private entry for internal consumers where required.
- **ALB listener rules**: forward requests to the currently active application target group.
- **Blue and Green target groups**: represent the two application release slots.
- **EC2 Auto Scaling Group**: maintains the EC2 container-host fleet.
- **Launch Template**: defines EC2 instance configuration and bootstrap behavior.
- **Container runtime**: runs the selected application revision on each host.
- **Dedicated ASG health target group**: provides the health endpoint used for ASG ELB health checks.
- **GitLab CI/CD**: validates, builds, publishes, deploys, tests, and promotes releases.
- **Terraform**: manages infrastructure resources that are in scope for a deployment.

## 3. Request and deployment flow

1. A client request reaches the appropriate ALB.
2. The listener rule forwards traffic to the active Blue or Green target group.
3. The target group routes traffic to healthy EC2 container hosts.
4. The ASG maintains configured fleet capacity.
5. During a release, CI/CD deploys the candidate revision into the inactive slot.
6. CI/CD validates readiness before changing listener-rule forwarding.
7. The previous slot is retained for a controlled rollback window.

Public and internal ALBs can forward to the same Blue/Green target groups when routing requirements and target-group configuration are compatible.

## 4. Health-check model

Application target groups determine whether application targets can receive traffic. The ASG also uses a dedicated health-check target group for EC2 replacement decisions.

The dedicated health endpoint should indicate whether an instance is suitable to remain in the fleet. Avoid coupling it to transient failures of unrelated downstream services; otherwise, a temporary dependency issue could trigger unnecessary instance replacement.

The high-level portfolio diagram may omit this supporting health-check target group to keep the drawing readable. It remains part of the detailed implementation design.

## 5. Blue/Green capacity

Blue and Green revisions may coexist on one EC2 instance during deployment, provided the host has sufficient CPU, memory, disk, network, and port capacity. The design must account for temporary overlap and must not assume both revisions always fit on the same host.

For larger workloads, separate capacity or an expanded fleet may be required during release.

## 6. Deployment modes

### Validation environment

Use a newly created, isolated VPC managed by Terraform for repeatable testing and validation. This keeps experiments separate from customer infrastructure.

### Customer production environment

Production deployment should be designed for the customer's existing VPC where appropriate. The implementation may consume existing VPC, subnet, security-group, and networking resources, or import selected resources into Terraform after an ownership and state review.

Do not assume the validation VPC should be copied into production.

## 7. Security and operations

- Use least-privilege IAM permissions for CI/CD.
- Prefer short-lived role credentials over long-lived access keys.
- Store application secrets in an appropriate secret-management service, not in Git.
- Restrict management access to private paths or approved administrative channels.
- Enable logs, metrics, alarms, and deployment audit trails appropriate to the workload.
- Review Terraform plans and environment-specific values before applying changes.

## 8. Scope boundaries

This repository is a public reference implementation. It contains no customer credentials, private keys, state files, or RaceHub-specific configuration. Production topology, capacity, network controls, observability, backup, and recovery requirements must be confirmed for each customer.

No production AWS deployment is claimed unless separately documented with verifiable evidence.
