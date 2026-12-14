# AWS EC2 Auto Scaling Container Platform

A practical AWS reference platform for containerized startup workloads that need horizontal scaling and controlled Blue/Green releases—without introducing Kubernetes operational overhead by default.

**Portfolio proposal:** [AWS Container Platform for Startups — Lean, Scalable & Zero-Downtime (EC2 + ASG)](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/)

## What this project demonstrates

- EC2 Auto Scaling for container-host capacity.
- Separate Public and Internal Application Load Balancers.
- Blue/Green release slots with coordinated traffic promotion and rollback.
- A dedicated ASG health-check Target Group, separate from application traffic.
- Terraform-based infrastructure management.
- GitLab CI/CD-based application delivery.
- Distinct infrastructure workflows for isolated validation and customer production environments.

## Architecture at a glance

The platform uses one EC2 Auto Scaling Group with two application release slots. Public and Internal traffic each have their own Blue and Green application Target Groups. A fifth, dedicated Health Target Group provides the health signal used by the ASG.

**Important:** only the dedicated Health Target Group is attached to the ASG. The four application Target Groups are managed separately for application routing and deployment. This prevents an inactive Blue/Green slot from making an otherwise healthy EC2 instance fail ASG health evaluation.

See [Architecture](docs/architecture.md) for the component diagram, traffic paths, health-check model, and deployment modes.

## Blue/Green release flow

1. Validate source changes and build the container image.
2. Publish an immutable image artifact to the configured registry.
3. Deploy the candidate revision to the inactive Blue/Green slot.
4. Verify candidate readiness through the relevant Public and Internal application Target Groups.
5. Promote production traffic by coordinating the applicable Public and Internal ALB listener rules.
6. Verify both traffic paths and retain the previous revision for rollback.

See the [Blue/Green deployment workflow](docs/blue-green-deployment.md).

## Technology stack

| Area | Technology |
|---|---|
| Cloud | Amazon Web Services |
| Compute | Amazon EC2 |
| Scaling | EC2 Auto Scaling |
| Traffic routing | Public and Internal Application Load Balancers |
| Application packaging | Docker |
| Infrastructure as Code | Terraform |
| CI/CD | GitLab CI/CD |
| Container registry | Configurable private registry, such as Amazon ECR |

## Repository layout

```text
.
├── docs/
│   ├── architecture.md
│   └── blue-green-deployment.md
├── scripts/
│   ├── terraform-check.sh
│   └── validate-routing.sh
└── terraform/
    ├── main.tf
    ├── variables.tf
    ├── outputs.tf
    ├── versions.tf
    └── README.md
```

- [Terraform configuration](terraform/) manages the ASG using an existing Launch Template, private subnet IDs, and the dedicated Health Target Group ARN.
- [Terraform check script](scripts/terraform-check.sh) runs formatting, initialization with backend disabled, and static validation.
- [Routing validation script](scripts/validate-routing.sh) validates active and candidate Blue/Green slot inputs locally.

The Terraform starter intentionally does not create the VPC, ALBs, listeners, application Target Groups, Launch Template, IAM roles, Health Agent, or application secrets. Read [terraform/README.md](terraform/README.md) before using it.

## Deployment modes

- **Validation:** create a new isolated VPC and supporting resources with Terraform for repeatable testing.
- **Customer production:** integrate with the customer's existing VPC and approved network resources. Importing existing infrastructure into Terraform requires an explicit ownership and state review.

These are separate deployment modes; the validation VPC is not assumed to be the production VPC.

## Validation and deployment status

This repository is a public engineering portfolio and reference implementation workspace.

- Architecture and deployment behavior are documented.
- Terraform and script validation results will be reported only after the corresponding checks have actually been run.
- No production AWS deployment is claimed by this repository at this stage.

Do not treat documentation or source files as evidence that AWS resources have already been provisioned. Add validation reports and deployment evidence only when available.

## Security

- Never commit AWS access keys, passwords, private keys, tokens, or other credentials.
- Never commit Terraform state files or secret-bearing variable files.
- Use short-lived, least-privilege credentials for CI/CD.
- Review commit history, workflow logs, and generated artifacts before publishing changes.
- Keep customer-specific configuration and private implementation details out of this public repository.

## Scope

This repository is a public reference for EC2, Auto Scaling, containers, ALB traffic routing, Blue/Green releases, Terraform, and CI/CD. Production topology, capacity, networking, security controls, observability, and recovery requirements must be tailored and validated for each customer environment.

---

For the service proposal and commercial scope, see the [portfolio page](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/).
