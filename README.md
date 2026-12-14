# AWS EC2 Auto Scaling Container Platform

Reusable Terraform and GitLab CI/CD components for deploying containerized applications on EC2 Auto Scaling Groups with coordinated Blue/Green releases.

> **Project documentation:** start at the [Documentation Hub](docs/README.md). Architecture decisions, detailed configuration, safety boundaries, and operational procedures live there—not in this README.

## Quick walkthrough

### 1. Get the repository

```bash
git clone https://github.com/wawangholanda/aws-ec2-asg-container-platform.git
cd aws-ec2-asg-container-platform
```

The repository is currently private. The clone and remote-include examples become available to external users after public release or through an approved mirror.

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

## Current status

This is a reusable platform reference and proposal implementation. A completed live AWS deployment or production canary is **not** claimed. See the [validation guide](docs/validation.md) for what has to be checked and what static/mock validation can—and cannot—prove.

## Support the project

If this project is useful to you, you can support its continued development.

**Indonesia — QRIS**

Scan the QRIS code below to support the project:

[![Support via QRIS](https://raw.githubusercontent.com/wawangholanda/wawangholanda.github.io/master/assets/images/qris.png)](https://raw.githubusercontent.com/wawangholanda/wawangholanda.github.io/master/assets/images/qris.png)

**International — Ko-fi**

[☕ Support via Ko-fi](https://ko-fi.com/wawangholanda)

Thank you for supporting open-source learning and continued development.
