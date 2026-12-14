# Consumer quick start

This guide configures an application repository to consume the shared pipeline. The application repository does not copy the shared deployment scripts.

**Access prerequisite:** this GitHub repository is currently private. The remote include URL and default anonymous Git clone become usable by external projects only after the repository is made public. Alternatively, publish an accessible GitLab mirror and use its project include; ensure the runners can read the same pinned release ref.

## 1. Add the remote include

Use a reviewed release tag in the URL:

```yaml
include:
  - remote: "https://raw.githubusercontent.com/wawangholanda/aws-ec2-asg-container-platform/stable-v1.0.0/templates/gitlab/ec2-container-platform.yml"

# Required: the application owns this test job.
test:
  stage: test
  script:
    - ./scripts/test.sh
```

The include URL and `PLATFORM_TEMPLATE_REF` must point to the same tag. The pipeline clones this public repository at that ref to retrieve the shared scripts, Packer files and runtime assets. Runners need outbound HTTPS access to the configured Git remote and HashiCorp release downloads. Set `PLATFORM_TEMPLATE_GIT_URL` only when using an approved mirror; the default points to this public GitHub repository.

## 2. Required application variables

Set these as GitLab project/group variables. Mark credentials and sensitive values protected and masked.

| Variable | Purpose |
|---|---|
| `SERVICE_NAME` | Stable service identifier, unique within the platform |
| `PLATFORM_TEMPLATE_REF` | Same reviewed tag as the remote include URL, e.g. `stable-v1.0.0` |
| `PLATFORM_TEMPLATE_GIT_URL` | Optional Git clone URL override when using an approved mirror |
| `AWS_REGION` | Deployment region |
| `HARBOR_HOST` | Container registry hostname |
| `HARBOR_USER_BUILD`, `HARBOR_TOKEN_BUILD` | Registry build credentials |
| `TARGET_ARCHITECTURE` | `arm64` or `amd64`; defaults to `arm64` |
| `PUBLIC_TG_BLUE_ARN`, `PUBLIC_TG_GREEN_ARN` | Public application target groups |
| `INTERNAL_TG_BLUE_ARN`, `INTERNAL_TG_GREEN_ARN` | Internal application target groups |
| `PUBLIC_STAGING_RULE_ARN`, `INTERNAL_STAGING_RULE_ARN` | Staging listener rules |
| `PUBLIC_PRODUCTION_RULE_ARN`, `INTERNAL_PRODUCTION_RULE_ARN` | Production listener rules |
| `AWS_ROLE_ARN` | ARN of the least-privilege IAM role trusted for this GitLab project/ref |
| `PACKER_SUBNET_ID`, `PACKER_SSH_CIDR` | Restricted AMI builder network inputs |

GitLab generates the `AWS_ID_TOKEN` job token automatically with audience `sts.amazonaws.com`; do not create it as a project variable. The shared AWS jobs exchange it for short-lived credentials using `AssumeRoleWithWebIdentity`. The exact IAM trust conditions, parameter names, service tags and optional variables must match the Terraform stack and deployment IAM contract. Do not paste example ARNs into production.

## 3. Runner and registry

The shared template defaults to the runner tag `deployment-runner`. Override `PLATFORM_RUNNER_TAG` if the consuming project uses a different protected runner.

Set `HARBOR_PROJECT` if the registry namespace differs from the GitLab project name. The build job publishes an immutable digest and passes that digest to downstream jobs.

## 4. AWS authentication

Configure GitLab OIDC federation and a least-privilege role for the consuming project/ref. Set the `AWS_ROLE_ARN` project variable; the shared AWS jobs request an ID token with audience `sts.amazonaws.com` and exchange it using STS. Do not create long-lived AWS access keys in CI variables. Review the IAM modules and [GitLab OIDC guide](../providers/aws/ec2-container-platform/iam/GITLAB-OIDC.md).

For self-managed GitLab, AWS must be able to fetch the OIDC discovery document and JWKS over public HTTPS. If the GitLab instance is private, follow the documented public discovery/JWKS hosting pattern and verify key rotation before enabling federation.

## 5. Deployment gates

Keep these values at their safe defaults until the corresponding live integration checks and written authorization are complete:

| Variable | Safe default |
|---|---|
| `ENABLE_AWS_DEPLOYMENT` | `false` |
| `AWS_DEPLOYMENT_APPROVAL` | empty |
| `ASG_BOOTSTRAP_RECONCILIATION_READY` | `false` |
| `ASG_SCALE_IN_DRAINING_READY` | `false` |
| `RUN_DATABASE_MIGRATIONS` | `false` |

A real AWS deployment requires setting `ENABLE_AWS_DEPLOYMENT=true` and the explicit approval value `CONFIRM-AWS-DEPLOYMENT`. Readiness flags are not approval shortcuts: only set them after the relevant live canary tests pass.

## 6. Release tags and application workflow

- Development builds run from the `development` branch.
- Production release jobs match tags beginning with `stable-v`.
- Promote the exact immutable image digest built by the pipeline.
- Review manual ASG administration actions independently from application release jobs.

## 7. First-use checklist

1. Confirm the application test job runs in the `test` stage.
2. Pin both the remote include URL and `PLATFORM_TEMPLATE_REF` to the same reviewed release.
3. Configure the deployment runner tag and registry credentials.
4. Configure GitLab OIDC and review the effective IAM permissions.
5. Publish the reviewed `EC2ContainerPlatform-Deploy-v1` SSM document using a separately authorized administrative identity. The application deployment role should only be able to invoke the exact approved document version; it should not manage or publish the document.
6. Review Terraform plans and confirm all target group/listener ARNs belong to the intended environment.
7. Run mock validation and GitLab CI Lint before enabling any AWS deployment gate.
8. Use the isolated new-VPC mode for proposal validation; use the existing-VPC mode only with customer network ownership explicitly defined.
