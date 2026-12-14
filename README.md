# AWS EC2 Auto Scaling Container Platform

A reusable GitLab CI/CD and Terraform platform for deploying Dockerized applications on Amazon EC2 Auto Scaling Groups with coordinated Blue/Green traffic management.

This repository is the versioned distribution of the reusable platform, prepared for public consumption after final validation and release. Application repositories consume the GitLab template; they do not copy the deployment pipeline implementation into each application repository.

**Service proposal:** [AWS Container Platform for Startups — Lean, Scalable & Zero-Downtime](https://wawangholanda.github.io/portfolio/aws-ec2-auto-scaling-container-platform/)

## What is reusable

- GitLab CI/CD template for build, staging, production, AMI validation, ASG refresh, scaling and administrative actions.
- Shared deployment and ALB routing scripts.
- Packer runtime AMI definition, bootstrap, health agent and boot reconciliation assets.
- Terraform modules and stack examples for isolated new-VPC validation and customer existing-VPC deployment.
- IAM policy examples and GitLab OIDC role modules.
- AWS-mocked regression tests for deployment orchestration, routing and capacity safety.

The application repository owns its test job, Dockerfile, service name, application configuration and environment-specific values. The shared platform owns the common deployment workflow and infrastructure implementation.

## Consume from an application repository

GitLab supports a remote include, so an application project can consume this template without copying its implementation. **Visibility prerequisite:** the GitHub repository is currently private. The raw GitHub include and unauthenticated clone shown below will only work for external consumers after the repository is made public, or after an equivalent public GitLab mirror is published. Do not use the snippet with the current private visibility.

```yaml
include:
  - remote: "https://raw.githubusercontent.com/wawangholanda/aws-ec2-asg-container-platform/stable-v1.0.0/templates/gitlab/ec2-container-platform.yml"

# The application project supplies its own test job.
test:
  stage: test
  image: alpine:3.20
  script:
    - echo "Replace with application-specific tests"
```

Set `PLATFORM_TEMPLATE_REF` in the consuming project to the same reviewed branch or release tag used by the include URL. For production use, pin a release tag such as `stable-v1.0.0`; do not consume `main`.

### Required application-project variables

Configure these under GitLab **Settings → CI/CD → Variables**. Protect and mask secrets; use environment-scoped variables where appropriate.

| Variable | Purpose |
|---|---|
| `SERVICE_NAME` | Unique service identifier |
| `PLATFORM_TEMPLATE_REF` | Same reviewed tag as the remote include |
| `AWS_REGION` | Target AWS region |
| `AWS_ROLE_ARN` | Least-privilege role trusted for this GitLab project/ref |
| `HARBOR_HOST` | Container registry hostname |
| `HARBOR_USER_BUILD`, `HARBOR_TOKEN_BUILD` | Registry build credentials |
| `TARGET_ARCHITECTURE` | `arm64` or `amd64` |
| `PUBLIC_TG_BLUE_ARN`, `PUBLIC_TG_GREEN_ARN` | Public Blue/Green application Target Groups |
| `INTERNAL_TG_BLUE_ARN`, `INTERNAL_TG_GREEN_ARN` | Internal Blue/Green application Target Groups |
| `PUBLIC_STAGING_RULE_ARN`, `INTERNAL_STAGING_RULE_ARN` | Staging listener rules |
| `PUBLIC_PRODUCTION_RULE_ARN`, `INTERNAL_PRODUCTION_RULE_ARN` | Production listener rules |
| `PACKER_SUBNET_ID`, `PACKER_SSH_CIDR` | Restricted Packer builder network |

The template also supports optional `PLATFORM_RUNNER_TAG`, `PLATFORM_TEMPLATE_GIT_URL` (approved mirror) and `HARBOR_PROJECT` overrides. See the [consumer quick start](docs/consumer-quick-start.md) for the full variable contract and IAM setup.

### AWS authentication and deployment gates

GitLab generates an OIDC ID token for the AWS jobs; the template exchanges it for short-lived credentials using `AWS_ROLE_ARN`. Do not create long-lived AWS access-key variables.

Keep deployment disabled until OIDC, IAM, SSM, AMI boot, health checks and rollback have passed in an authorized test environment:

| Variable | Safe default |
|---|---|
| `ENABLE_AWS_DEPLOYMENT` | `false` |
| `AWS_DEPLOYMENT_APPROVAL` | empty |
| `ASG_BOOTSTRAP_RECONCILIATION_READY` | `false` |
| `ASG_SCALE_IN_DRAINING_READY` | `false` |
| `RUN_DATABASE_MIGRATIONS` | `false` |

A real AWS deployment requires explicit enablement and the generic confirmation value `CONFIRM-AWS-DEPLOYMENT`. The SSM deployment document must be published separately by an authorized administrator; the application role should only invoke its approved version.

**Current access status:** this GitHub repository is still Private. External application repositories can use the raw GitHub include only after the repository is made Public or an accessible mirror is published.

## Architecture

- One shared EC2 Auto Scaling Group fleet with two application release slots (Blue and Green).
- Separate Public and Internal Application Load Balancers.
- Four application Target Groups: Public Blue/Green and Internal Blue/Green.
- A fifth, dedicated Health Target Group attached to the ASG for ELB health evaluation.
- Public and Internal production listener rules are promoted together; a failed second-side update must roll back the first side.
- EC2 boot reconciliation and the Health Agent are part of the instance readiness contract.

Only the dedicated Health Target Group is attached to the ASG. Application Target Groups are managed separately for deployment and routing.

See [Architecture](docs/architecture.md) and [Blue/Green deployment](docs/blue-green-deployment.md).

## Terraform deployment modes

| Mode | Network ownership | Use |
|---|---|---|
| New VPC | Terraform creates the isolated VPC and supporting network | Disposable validation and proposal testing |
| Existing VPC | Customer retains ownership of VPC, subnets and routing | Customer implementation |

These modes use separate examples and state. Do not import or manage customer networking without explicit ownership and change-management approval. Start with [Terraform examples](providers/aws/ec2-container-platform/terraform/examples/README.md).

## Repository layout

```text
templates/gitlab/                 Reusable GitLab include
templates/aws-ec2-container-platform/ Shared deployment scripts and compose
providers/aws/ec2-container-platform/
  iam/                            IAM policies and validation
  packer/                         Runtime AMI and bootstrap
  ssm-documents/                  Restricted SSM deployment document
  terraform/
    modules/                      Reusable Terraform modules
    examples/new-vpc/             Isolated validation mode
    examples/existing-vpc/        Customer VPC mode
    stacks/                       Composed platform stack
tests/aws-ec2-container-platform/ AWS-mocked regression tests
docs/                             Architecture, workflow and consumer guides
```

## Validate locally

Requirements: Bash, jq, Python 3, ShellCheck, Terraform 1.15.8 and Packer 1.16.3 for Packer validation.

```bash
bash tests/aws-ec2-container-platform/run-shell-validation.sh
terraform -chdir=terraform init -backend=false
terraform -chdir=terraform validate
terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/new-vpc init -backend=false
terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/new-vpc validate
terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/existing-vpc init -backend=false
terraform -chdir=providers/aws/ec2-container-platform/terraform/examples/existing-vpc validate
terraform -chdir=providers/aws/ec2-container-platform/terraform/stacks/ec2-container-platform init -backend=false
terraform -chdir=providers/aws/ec2-container-platform/terraform/stacks/ec2-container-platform validate
```

The root GitLab pipeline runs offline/static validation and mock tests. It does not create AWS resources.

## Safety defaults and live-test boundary

- `ENABLE_AWS_DEPLOYMENT=false`
- `AWS_DEPLOYMENT_APPROVAL` is empty unless an authorized operator explicitly sets `CONFIRM-AWS-DEPLOYMENT`.
- `ASG_BOOTSTRAP_RECONCILIATION_READY=false`
- `ASG_SCALE_IN_DRAINING_READY=false`
- Automatic Target Tracking scale-in remains disabled by default.
- AMI build, ASG refresh, scheduled scaling and production actions require their documented gates.

**This repository does not claim a completed live AWS deployment or production canary.** Static validation and AWS-mocked tests cannot prove IAM policy behavior, GitLab OIDC federation, SSM connectivity, AMI boot behavior, target health, ASG lifecycle hooks, ALB switching in AWS, or rollback under live failure. Those require an explicitly authorized test account and change window.

## Security

Never commit credentials, Terraform state, plan files, private keys, real `terraform.tfvars`, account-specific ARNs, customer domains or private network identifiers. Use GitLab OIDC and least-privilege IAM roles where supported. Keep all real environment values in protected/masked CI variables or approved secret stores.

## Source repositories

The vendored implementation is assembled from the maintained engineering repositories. See [Source map and update process](docs/source-map.md) for provenance and refresh rules.
