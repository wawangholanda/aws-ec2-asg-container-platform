# Platform Architecture

## 1. Purpose

This document describes a startup-oriented AWS container platform using EC2 Auto Scaling, Application Load Balancers, Docker, Terraform, and GitLab CI/CD.

The baseline avoids Kubernetes by default. It is intended for workloads that need repeatable deployments, horizontal scaling, and controlled releases without taking on EKS operational overhead before it is justified.

## 2. Architecture overview

The reference topology uses one EC2 Auto Scaling Group (ASG) and two application release slots, Blue and Green. Public and Internal traffic paths are kept separate, with dedicated application Target Groups for each path and slot.

~~~mermaid
flowchart TB
  Internet["Internet clients"] --> PublicALB["Public ALB"]
  Private["Private VPC clients"] --> InternalALB["Internal ALB"]

  PublicALB --> PubBlue["Public Blue TG"]
  PublicALB --> PubGreen["Public Green TG"]
  InternalALB --> IntBlue["Internal Blue TG"]
  InternalALB --> IntGreen["Internal Green TG"]
  InternalALB --> HealthTG["Dedicated Health TG"]

  subgraph ASG["EC2 Auto Scaling Group"]
    Fleet["EC2 container-host fleet"]
    Blue["Blue application slot"]
    Green["Green application slot"]
    Health["Instance health endpoint"]
    Fleet --> Blue
    Fleet --> Green
    Fleet --> Health
  end

  PubBlue --> Fleet
  PubGreen --> Fleet
  IntBlue --> Fleet
  IntGreen --> Fleet
  HealthTG --> Health

  Pipeline["GitLab CI/CD"] -->|"Deploy and promote"| Fleet
~~~

The five Target Groups have distinct responsibilities:

| Target Group | Attached to | Responsibility |
|---|---|---|
| Public Blue | Public ALB | Routes public traffic to Blue |
| Public Green | Public ALB | Routes public traffic to Green |
| Internal Blue | Internal ALB | Routes private traffic to Blue |
| Internal Green | Internal ALB | Routes private traffic to Green |
| Dedicated Health | ASG health integration via Internal ALB | Supplies the health signal used by ASG ELB health checks |

**Only the Dedicated Health Target Group is attached to the ASG.** The four application Target Groups are managed separately by instance bootstrap and deployment operations. This prevents a stopped or passive Blue/Green slot from marking the whole EC2 instance unhealthy.

## 3. Logical components

- **Public ALB:** receives internet-facing application traffic.
- **Internal ALB:** provides private entry for internal consumers.
- **Listener rules:** select the active Blue or Green application Target Group independently for staging and production routes.
- **Application Target Groups:** four groups separate Public/Internal paths and Blue/Green release slots.
- **Dedicated Health Target Group:** provides the instance-level health signal consumed by the ASG.
- **EC2 Auto Scaling Group:** maintains the EC2 container-host fleet.
- **Launch Template:** defines EC2 instance configuration and bootstrap behavior.
- **Container runtime:** runs the application revision in the selected slot.
- **GitLab CI/CD:** validates, builds, publishes, deploys, tests, and promotes releases.
- **Terraform:** manages the infrastructure resources included in the deployment scope.

## 4. Request and deployment flow

1. A client request reaches the appropriate Public or Internal ALB.
2. The listener rule forwards traffic to the selected Blue or Green application Target Group for that traffic path.
3. The application Target Group routes requests to healthy EC2 container hosts running the selected slot.
4. The ASG maintains the configured fleet capacity and evaluates instance health through the dedicated Health Target Group.
5. During a release, CI/CD deploys the candidate revision into the inactive slot.
6. CI/CD validates candidate readiness through the corresponding application Target Groups before changing listener rules.
7. When both public and internal production paths are required, promotion coordinates their listener updates and verifies the resulting state.
8. The previous revision remains available for a controlled rollback window.

## 5. Health-check model

Application Target Groups determine whether application targets can receive traffic. The ASG uses a separate dedicated Health Target Group for EC2 replacement decisions.

The health endpoint should represent whether an instance is suitable to remain in the fleet. It must not depend on an inactive application slot or turn a transient failure of an unrelated downstream dependency into an instance-level failure that could trigger unnecessary replacement.

The dedicated Health Target Group is an operational component and may be omitted from a simplified portfolio illustration. It remains part of the detailed implementation design.

## 6. Blue/Green capacity

Blue and Green revisions may coexist on one EC2 instance during deployment, provided the host has sufficient CPU, memory, disk, network, and port capacity. The design must account for temporary overlap and must not assume both revisions always fit on the same host.

For larger workloads, temporary additional fleet capacity or a separate deployment-capacity strategy may be required.

## 7. Deployment modes

### Validation environment

Use a newly created, isolated VPC managed by Terraform for repeatable testing and validation. This keeps experiments separate from customer infrastructure.

### Customer production environment

Production deployment should be designed for the customer's existing VPC where appropriate. The implementation may consume existing VPC, subnet, security-group, and networking resources, or import selected resources into Terraform after an ownership and state review.

Do not assume the validation VPC should be copied into production.

## 8. Security and operations

- Use least-privilege IAM permissions for CI/CD.
- Prefer short-lived role credentials over long-lived access keys.
- Store application secrets in an appropriate secret-management service, not in Git.
- Restrict management access to private paths or approved administrative channels.
- Enable logs, metrics, alarms, and deployment audit trails appropriate to the workload.
- Review Terraform plans and environment-specific values before applying changes.

## 9. Scope boundaries

This repository is a public reference implementation. It contains no customer credentials, private keys, state files, or customer-specific configuration. Production topology, capacity, network controls, observability, backup, and recovery requirements must be confirmed for each customer.

No production AWS deployment is claimed unless separately documented with verifiable evidence.
