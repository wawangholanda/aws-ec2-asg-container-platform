# AWS EC2 Auto Scaling Container Platform

Reusable Terraform and GitLab CI/CD components for deploying containerized applications on EC2 Auto Scaling Groups with coordinated Blue/Green releases.

> **Project documentation:** start at the [Documentation Hub](docs/README.md). Architecture decisions, detailed configuration, safety boundaries, and operational procedures live there—not in this README.

## Architecture at a glance

The platform uses one EC2 Auto Scaling Group with Blue and Green application slots. Public and private clients enter through separate load balancers, while GitLab CI/CD deploys and validates a candidate release before coordinated traffic promotion.

~~~mermaid
flowchart TB
  Internet["Internet clients"] --> PublicALB["Public ALB"]
  VPC["Approved VPC clients"] --> InternalALB["Internal ALB"]
  PublicALB --> PubBlue["Public Blue TG"]
  PublicALB --> PubGreen["Public Green TG"]
  InternalALB --> IntBlue["Internal Blue TG"]
  InternalALB --> IntGreen["Internal Green TG"]
  InternalALB --> HealthTG["Dedicated Health TG"]
  subgraph ASG["Shared ASG"]
    Fleet["EC2 fleet"]
    Blue["Blue application slot"]
    Green["Green application slot"]
    Agent["Health Agent :9000"]
    Fleet --> Blue
    Fleet --> Green
    Fleet --> Agent
  end
  PubBlue --> Fleet
  PubGreen --> Fleet
  IntBlue --> Fleet
  IntGreen --> Fleet
  HealthTG --> Agent
  SSM["Atomic SSM deployment state"] --> Fleet
  GitLab["GitLab CI/CD"] -->|"SSM Run Command"| Fleet
  Fleet --> TerminationHook["ASG termination lifecycle hook"]
  TerminationHook --> DrainLambda["Lambda drains all four application target groups"]
  DrainLambda --> Complete["Complete lifecycle action"]
~~~

**Release principle:** deploy the candidate to the inactive slot, validate it, then coordinate the production listener switch across Public and Internal ALBs. The dedicated Health Target Group is separate from the four application Target Groups and provides the ASG health signal.

For the detailed topology, component responsibilities, and deployment boundaries, see [Architecture](docs/architecture.md) and [Blue/Green deployment](docs/blue-green-deployment.md).

## Quick walkthrough

### 1. Get the repository

```bash
git clone https://github.com/wawangholanda/aws-ec2-asg-container-platform.git
cd aws-ec2-asg-container-platform
```

### 2. Choose how to provision the network

- **Testing / proposal validation:** use the [new-VPC example](providers/aws/ec2-container-platform/terraform/examples/new-vpc/README.md). Terraform creates an isolated VPC for the test environment.
- **Customer environment:** use the [existing-VPC example](providers/aws/ec2-container-platform/terraform/examples/existing-vpc/README.md). It consumes approved VPC and subnet IDs and leaves customer networking under customer ownership.

Both examples have their own variables, backend example, preflight checks, and step-by-step instructions. Keep their Terraform states separate.

### 3. Validate before applying

Run the repository's [validation guide](docs/validation.md), review the Terraform plan, and confirm the resources and costs before applying. Static validation and mocked tests do not prove a live AWS deployment.

### 4. Connect an application repository

An application repository can include the shared GitLab pipeline rather than copying its implementation:

```yaml
include:
  - remote: "https://raw.githubusercontent.com/wawangholanda/aws-ec2-asg-container-platform/stable-v1.0.0/templates/gitlab/ec2-container-platform.yml"
```

Pin the include and `PLATFORM_TEMPLATE_REF` to the same reviewed release tag. Configure the required variables and OIDC role by following the [consumer quick start](docs/consumer-quick-start.md). Do not enable AWS deployment gates until the live prerequisites have been tested and approved.

## Documentation

- [Documentation Hub](docs/README.md) — guides and reference index
- [Terraform walkthrough](docs/terraform-quick-start.md) — choose and run a deployment example
- [Consumer quick start](docs/consumer-quick-start.md) — integrate the GitLab template
- [Architecture](docs/architecture.md)
- [Blue/Green deployment](docs/blue-green-deployment.md)
- [GitLab CI/CD workflow](docs/ci-cd-workflow.md)
- [Validation guide](docs/validation.md)
- [Source map and update process](docs/source-map.md)

## Implementation and adoption

This repository provides reusable Terraform components, deployment examples, and GitLab CI/CD templates for an EC2 Auto Scaling container platform. It is intended as a practical starting point for teams that want to adopt or adapt this deployment pattern.

Every AWS environment has its own account, network, security, and operational requirements. I can help review the target architecture, adapt the configuration to an existing or new VPC, implement the deployment workflow, and validate it in the customer's AWS environment.

The repository documents the implementation approach and validation boundaries. Environment-specific deployment evidence and operational results can be added as those validations are carried out.

## Support the project

If this project is useful to you, you can support its continued development.

**Indonesia — QRIS**

Scan the QRIS code below to support the project:

[![Support via QRIS](https://raw.githubusercontent.com/wawangholanda/wawangholanda.github.io/master/assets/images/qris.png)](https://raw.githubusercontent.com/wawangholanda/wawangholanda.github.io/master/assets/images/qris.png)

**International — Ko-fi**

[☕ Support via Ko-fi](https://ko-fi.com/wawangholanda)

Thank you for supporting open-source learning and continued development.
