# GitLab CI/CD Workflow

## Reusable application pipeline

Application repositories include `templates/gitlab/ec2-container-platform.yml` from a reviewed public release tag. The application owns its test job; the shared template owns the common container build and deployment workflow.

```mermaid
flowchart TD
  A[Application commit or stable release tag] --> B[Application test job]
  B --> C[Build and push immutable image]
  C --> D[Deploy candidate to staging]
  D --> E[Deploy production on stable release]
  E --> F[Build and validate clean runtime AMI]
  F --> G[Configure ASG with validated AMI]
  G --> H[Optional scaling and admin operations]
```

## Pipeline stages

| Stage | Purpose | Trigger / guard |
|---|---|---|
| `test` | Application-owned tests and checks | Defined by consuming application |
| `build` | Build and push immutable image digest | `development` branch or `stable-v*` tag |
| `staging` | Deploy candidate to staging slot | Explicit AWS deployment enablement and approval |
| `production` | Promote release to production | Stable release tag plus staging dependency and approval |
| `create_ami_validate` | Build a clean runtime AMI with Packer and verify architecture/state | Stable release and deployment approval |
| `configure_asg` | Perform guarded ASG Instance Refresh using validated AMI | Stable release and deployment approval |
| `configure_scaling` | Configure Target Tracking and scheduled scaling | Explicit administrative action and safety gates |
| `admin_asg` | Preview or execute an approved ASG administrative action | Web pipeline action selector and explicit approval |

The exact jobs and rules are defined in [the reusable GitLab template](../templates/gitlab/ec2-container-platform.yml). The root `.gitlab-ci.yml` in this repository is a separate validation pipeline; it does not deploy this repository to AWS.

## Deployment and promotion safety

- The pipeline publishes an immutable image digest and passes that digest to downstream deployment jobs.
- Staging and production deployments use separate SSM Parameter Store paths.
- Public and Internal listener rules are managed as a coordinated pair.
- The deployment helper verifies candidate target health before promotion and attempts rollback if the second listener update fails.
- ASG AMI and instance-type refreshes remain blocked until boot reconciliation is explicitly declared ready.
- Target Tracking scale-in is disabled by default; scale-in and scheduled actions remain gated by termination-draining readiness.
- Database migrations are opt-in and disabled by default.

## Approval defaults

```text
ENABLE_AWS_DEPLOYMENT=false
AWS_DEPLOYMENT_APPROVAL=
ASG_BOOTSTRAP_RECONCILIATION_READY=false
ASG_SCALE_IN_DRAINING_READY=false
RUN_DATABASE_MIGRATIONS=false
```

Real AWS jobs require an authorized operator to enable deployment and provide the generic confirmation value `CONFIRM-AWS-DEPLOYMENT`. Readiness flags must only be enabled after their corresponding live integration tests pass. They are not a substitute for review or change approval.

## Validation boundary

The root validation pipeline runs Terraform static validation and AWS-mocked shell regression tests. It does not provision AWS resources. GitLab CI Lint, IAM/OIDC validation, AMI build and staging canary tests must be run in an explicitly authorized environment before production use.
