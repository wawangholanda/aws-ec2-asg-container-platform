# AWS EC2 Auto Scaling Container Platform

A container-based AWS platform reference for startups that need controlled scaling and safer application releases without introducing Kubernetes operational overhead by default.

**Portfolio proposal:** [AWS Container Platform for Startups — Lean, Scalable & Zero-Downtime (EC2 + ASG)](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/)

## Project goals

- Run containerized applications on Amazon EC2.
- Use an EC2 Auto Scaling Group (ASG) to manage compute capacity.
- Route application traffic through an Application Load Balancer (ALB).
- Support Blue/Green application releases with controlled traffic promotion and rollback.
- Define infrastructure as code with Terraform.
- Automate build and deployment workflows through CI/CD.
- Keep the baseline simpler than a Kubernetes platform where Kubernetes is not yet justified.

## High-level architecture

The platform uses the following building blocks:

1. **Public and Internal Application Load Balancers** — provide the required external and internal traffic entry points.
2. **ALB listener rules** — select the active Blue or Green application target group. Public and Internal ALB listener rules can use the corresponding shared Blue/Green target groups when their target configuration is compatible.
3. **Blue/Green target groups** — represent the two application revisions. CI/CD controls traffic promotion and rollback by updating the relevant listener rules.
4. **EC2 Auto Scaling Group and container hosts** — provide the compute capacity on which application containers run.
5. **CI/CD pipeline** — builds and publishes container images, deploys the candidate revision, validates it, and coordinates traffic switching.

During a Blue/Green deployment, both application revisions can run side by side on the same EC2 host, subject to available instance capacity and the deployment configuration.

> The public portfolio diagram is intentionally simplified for readability. The implementation design may include supporting resources that are not shown in the high-level diagram.

## Health checks and Target Groups

The implementation design distinguishes application traffic routing from ASG instance health evaluation:

- **Blue and Green application Target Groups** are used by ALB listener rules to route traffic to the selected application revision.
- **A dedicated health-check Target Group** is used for the ASG Elastic Load Balancing health check.
- The health-check Target Group is an operational component and may be omitted from the simplified portfolio diagram.

The health endpoint should represent whether the instance is suitable to remain in service for its ASG. It should not turn a transient downstream dependency failure into an instance-level failure that could trigger unnecessary instance replacement.

## Deployment workflow

The intended release flow is:

1. Validate source changes and build the container image.
2. Publish the image to the configured container registry.
3. Deploy the candidate revision to the inactive Blue/Green slot.
4. Run readiness and deployment validation.
5. Promote traffic by updating the applicable ALB listener rules.
6. Retain the previous revision for a controlled rollback path.

The exact pipeline stages, approval gates, health checks, and rollback behavior must be configured and validated for the target environment before production use.

## Infrastructure and tooling

| Area | Technology |
|---|---|
| Cloud | Amazon Web Services (AWS) |
| Compute | Amazon EC2 |
| Scaling | EC2 Auto Scaling |
| Traffic routing | Application Load Balancer |
| Application packaging | Docker |
| Infrastructure as Code | Terraform |
| CI/CD | GitLab CI/CD |
| Container registry | Configurable; for example, Amazon ECR or a compatible private registry |

## Validation and deployment status

This repository is a public engineering portfolio and reference implementation workspace.

- **Architecture:** documented in the linked portfolio proposal.
- **Terraform and pipeline validation:** results will be recorded here only after the corresponding checks have actually been run.
- **AWS deployment:** no production AWS deployment is claimed by this repository at this stage.

Do not treat the architecture description as evidence that AWS resources have already been provisioned. Validation reports, screenshots, and deployment evidence will be added as they become available.

## Repository structure

Current repository layout:

- [`docs/architecture.md`](docs/architecture.md) — logical components, request flow, health checks, and validation versus production deployment modes.
- [`docs/blue-green-deployment.md`](docs/blue-green-deployment.md) — release stages, promotion safeguards, rollback, and capacity considerations.
- [`terraform/`](terraform/) — starter ASG configuration that consumes an existing Launch Template, subnets, and Blue/Green/health target groups.
- [`scripts/terraform-check.sh`](scripts/terraform-check.sh) — Terraform formatting, initialization, and static validation helper.
- [`scripts/validate-routing.sh`](scripts/validate-routing.sh) — local validation of active and candidate Blue/Green slot inputs.
- [`.gitignore`](.gitignore) — excludes Terraform state, variable files, credentials, and local artifacts.

The Terraform starter does not create a VPC, ALBs, listeners, target groups, IAM roles, or application secrets. See [`terraform/README.md`](terraform/README.md) before using it.

## Security notes

- Never commit AWS access keys, passwords, private keys, tokens, or other credentials.
- Never commit Terraform state files or secret-bearing variable files.
- Use short-lived, least-privilege credentials and an approved secret-management mechanism for CI/CD.
- Review commit history, workflow logs, and generated artifacts before publishing changes.
- Keep customer-specific configuration and internal RaceHub implementation details out of this public repository.

## Scope

This repository documents a reference platform for AWS EC2, Auto Scaling, containers, Blue/Green traffic routing, Terraform, and CI/CD. Production topology, capacity, networking, security controls, observability, and recovery requirements must be tailored and validated for each customer environment.

---

For the service proposal and commercial scope, see the [portfolio page](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/).
