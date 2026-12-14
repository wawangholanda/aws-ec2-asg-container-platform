# AWS EC2 Auto Scaling Container Platform

A reference solution for startups and growing teams that need a scalable container platform on AWS using EC2 Auto Scaling—without adopting Kubernetes before its operational overhead is justified.

**Service proposal:** [AWS Container Platform for Startups — Lean, Scalable & Zero-Downtime (EC2 + ASG)](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/)

**Need help implementing this architecture?** I can help assess an existing AWS environment, design the target architecture, provision the infrastructure, and implement the deployment workflow based on your application and operational requirements. Contact me through [GitHub](https://github.com/wawangholanda) or the portfolio proposal above.

## The problem this addresses

Containerized applications often outgrow a single VM, but moving directly to Kubernetes may introduce more operational complexity than a small team needs. This reference architecture demonstrates another path: Docker workloads on EC2, managed by an Auto Scaling Group, fronted by separate Public and Internal Application Load Balancers, with controlled Blue/Green releases.

## What the solution covers

- EC2 Auto Scaling for container-host capacity.
- Separate Public and Internal Application Load Balancers.
- Four application Target Groups: Public Blue/Green and Internal Blue/Green.
- A fifth, dedicated Health Target Group for ASG ELB health evaluation.
- Blue/Green deployment with coordinated production traffic promotion and rollback.
- Terraform-based infrastructure management.
- GitLab CI/CD workflow design and validation.
- Separate deployment modes for isolated validation and customer production environments.

## Architecture at a glance

The platform uses one EC2 Auto Scaling Group with two application release slots. Public and Internal traffic each have their own Blue and Green application Target Groups.

**Important Target Group design:** only the dedicated Health Target Group is attached to the ASG. The four application Target Groups are managed separately for application routing and deployment. A Target Group can be associated with only one load balancer, so Public and Internal ALBs use separate application Target Groups.

See [Architecture](docs/architecture.md) for the component diagram, traffic paths, health-check model, and deployment modes.

## Blue/Green release flow

1. Validate source changes and build the container image.
2. Publish an immutable image artifact to the configured registry.
3. Deploy the candidate revision to the inactive Blue/Green slot.
4. Verify candidate readiness through the relevant Public and Internal application Target Groups.
5. Promote production traffic by coordinating the applicable Public and Internal ALB listener rules.
6. Verify both traffic paths and retain the previous revision for rollback.

See [Blue/Green deployment](docs/blue-green-deployment.md) and the [CI/CD workflow](docs/ci-cd-workflow.md).

## Technology

| Area | Technology |
|---|---|
| Cloud | Amazon Web Services |
| Compute and scaling | Amazon EC2 and EC2 Auto Scaling |
| Traffic routing | Public and Internal Application Load Balancers |
| Application packaging | Docker |
| Infrastructure as Code | Terraform |
| CI/CD | GitLab CI/CD |
| Container registry | Customer-selected private registry, such as Amazon ECR |

## Repository layout

```text
.
├── .gitlab-ci.yml
├── README.md
├── docs/
│   ├── architecture.md
│   ├── blue-green-deployment.md
│   ├── ci-cd-workflow.md
│   └── validation.md
├── evidence/
│   ├── terraform/
│   ├── routing/
│   ├── pipeline/
│   └── screenshots/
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

## Validate the repository

The repository includes a GitLab pipeline for static Terraform checks and local Blue/Green routing-input tests. It does **not** provision AWS resources or deploy an application.

See [Validation guide](docs/validation.md) for local commands and evidence collection instructions. Actual command output and pipeline screenshots should be added under [evidence/](evidence/) only after the checks have run.

## Deployment modes

- **Isolated validation:** create a new test VPC and supporting resources with Terraform for repeatable validation.
- **Customer production:** integrate with the customer's existing VPC and approved network resources. Importing existing infrastructure into Terraform requires an explicit ownership, state, and change-management review.

These are separate deployment modes. The validation VPC is not assumed to be the production VPC.

## Current implementation status

This is a public engineering portfolio and implementation reference. Architecture and deployment behavior are documented, and the repository provides a focused Terraform ASG starter plus non-provisioning validation scripts.

**No AWS deployment, live Auto Scaling test, ALB traffic switch, or production rollback is claimed at this stage.** The current GitLab pipeline validates repository code and routing inputs only. AWS implementation and environment-specific integration are delivery work to be scoped with each customer.

## Security and customer boundaries

- Never commit AWS access keys, passwords, private keys, tokens, Terraform state, or secret-bearing variable files.
- Use short-lived, least-privilege credentials for CI/CD.
- Do not publish customer identifiers, account details, private network information, or screenshots containing secrets.
- Keep customer-specific implementation details in the customer's private environment and repositories.

## Scope and engagement

The reference is a starting point, not a one-size-fits-all production template. Implementation scope depends on the customer's application, network, security requirements, availability objectives, capacity profile, registry, and CI/CD platform.

For setup and implementation assistance, see the [service proposal](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/).
