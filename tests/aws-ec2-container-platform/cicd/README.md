# CI/CD tests

Automated validation for shell scripts, pipeline configuration, and deployment behavior.

## Image and metadata checks

- Validate the shared pipeline defaults `IMAGE_PLATFORM` to `linux/arm64`.
- Validate the build job uses Docker Buildx with the configured platform and pushes one image reference.
- Validate the dotenv artifact exports `IMAGE_REF`, `IMAGE_TAG`, and `APP_VERSION`.
- Validate staging and production use the same build artifact and do not rebuild.
- Validate staging metadata is written only after successful staging deployment.
- Validate production metadata is written only after successful production deployment.
- Validate SSM metadata writes target only the service's `app/image` and `app/version` paths.
- Validate the example Dockerfile uses `TARGETOS` and `TARGETARCH` rather than hardcoding AMD64.

## AMI build and validation checks

- Validate the Packer template selects a Canonical Ubuntu 24.04 ARM64 EBS/HVM base image.
- Validate the runtime provisioning script installs Docker Engine, Docker Compose v2, Docker Buildx, AWS CLI, and SSM Agent.
- Validate the AMI build does not snapshot a live application EC2 or include application environment secrets.
- Validate the temporary Packer SSH ingress is restricted to `PACKER_SSH_CIDR`.
- Validate the pipeline waits for AMI availability and checks ARM64, HVM, EBS, and target instance-type compatibility.
- Validate the job exports the validated AMI ID as a dotenv artifact for `configure_asg`.

## Launch Template and ASG refresh checks

- Validate `deploy_production` runs automatically for `stable-v*` tags after staging and reuses the build dotenv artifact without rebuilding.
- Validate the release-only `create_ami_validate` job clones the private `platform-infrastructure` GitLab mirror at `PLATFORM_INFRASTRUCTURE_REF`, because a remote include does not check out the shared template repository.
- Validate the release-only `configure_asg` job consumes the AMI dotenv artifact and clones the private `platform-cicd` GitLab mirror at `PLATFORM_CICD_REF`.
- Validate the script reads ASG identity from the Terraform-managed SSM paths and refuses a Launch Template ID mismatch.
- Validate the ASG uses a pinned numeric Launch Template version; reject `$Latest` and `$Default`.
- Validate `configure_asg.sh` fails closed unless `ASG_BOOTSTRAP_RECONCILIATION_READY=true` and the ASG health check type is `ELB`; the pipeline default must remain false until boot-time app reconciliation is implemented and tested.
- Validate a new Launch Template version inherits the source version and overrides only `ImageId`.
- Validate AMI architecture is compatible with the ASG Launch Template instance type before updating the ASG.
- Validate max capacity can accommodate the configured Instance Refresh surge before making changes.
- Validate the ASG is updated to the exact numeric version and Instance Refresh uses explicit desired configuration, health percentages, warmup, skip matching, and auto rollback.
- Validate SSM CI-owned Launch Template version and AMI ID are updated only after a successful refresh and final ASG version verification.
- Validate start/timeout/failure paths do not publish the new SSM metadata and attempt safe rollback where supported.
- Validate the runner IAM example includes Packer EC2 build permissions, Launch Template version creation, ASG update/Instance Refresh/rollback permissions, and SSM metadata read/write permissions.

## Instance size selection checks

- Validate GitLab web-triggered pipelines expose five separate manual jobs in the `change_i_type` stage, independent of application release tags, one for each resource category.
- Validate each job defines a job-scoped `inputs.instance_type` string input with a non-empty default and an options list.
- Validate every dropdown option includes an AWS Graviton instance type, vCPU count, RAM in GiB, and advertised network tier.
- Validate pipeline-level resource-profile dropdown variables are absent.
- Validate each job extracts only the instance type prefix from its selected display string and passes it to the AWS adapter.
- Validate the AWS adapter maps each job name to exactly one allowed instance family/category and rejects cross-category selections.
- Validate the adapter checks the selected type against the live EC2 regional catalog and rejects non-ARM64 types.
- Validate the existing script checks active AMI architecture, pinned Launch Template version, ASG capacity/surge, and active Instance Refresh before changing the ASG.
- Validate the new Launch Template version inherits all settings and overrides only `InstanceType`.
- Validate SSM instance type/version metadata is published only after successful refresh and ASG version verification.
- Validate provider-specific names appear only in AWS-specific dropdowns and adapter logs; future cloud providers can add their own adapter/catalog options.


- Validate the target instance type supports the active AMI architecture and the Launch Template's configured ENI count.
- Validate ENA/EFA requirements, EBS optimization, and instance-store mappings against the target instance-type capabilities when those features are configured.
- Validate the Launch Template retains an explicit IAM instance profile and security group configuration.
- Validate IMDSv2 is enforced with `MetadataOptions.HttpTokens=required`.
- Validate a newly created Launch Template version is compared with its source after removing only `InstanceType`; reject any other configuration difference.
- Validate the Instance Refresh timeout path requests rollback using the ASG name and does not publish SSM metadata before success.

- Validate the AWS adapter is executed from each job's `script`, after the selected job input has been converted to `TARGET_INSTANCE_TYPE`; it must not run in `before_script`.
- Validate the preflight checks every AZ represented by the ASG subnets for an offering of the selected instance type.
- Validate subnet free IPv4 address checks account for the calculated Instance Refresh surge and fail before creating a Launch Template version.
- Validate accelerated `g5g` changes fail unless `GPU_RUNTIME_READY=true`; the default remains false until a GPU-enabled runtime AMI is built and tested.

## Target Tracking scaling checks

- Validate `stable-v*` tag pipelines do not include web-only Scheduled Scaling, Target Tracking, or instance-type jobs.
- Validate the pipeline has ten manual CPU Target Tracking jobs from 10% through 100% in 10% increments, plus one manual disable job.
- Validate Target Tracking jobs are available from GitLab web-triggered pipelines and are not restricted to application release tags.
- Validate all target jobs use the same stable per-service policy name and predefined `ASGAverageCPUUtilization` metric.
- Validate changing the target updates the existing policy rather than creating additional policies.
- Validate the disable job deletes only the platform-managed CPU Target Tracking policy.
- Validate the helper reads the ASG name from the Terraform-managed SSM identity parameter and checks the ASG capacity invariant.
- Validate target values are restricted to 10..100 in 10-point increments and warmup is a non-negative integer.
- Validate Target Tracking jobs share the ASG resource group to serialize concurrent ASG operations.
- Validate runner IAM permissions cover SSM identity read, ASG describe, PutScalingPolicy, and DeletePolicy with least-privilege scoping.

## Scheduled Scaling checks

- Validate the pipeline exposes manual Create, Update, and Delete scheduled-scaling jobs from GitLab web-triggered pipelines, independent of application release tags.
- Validate each job uses job-scoped inputs and the shared scheduled-scaling helper from the `platform-cicd` GitLab mirror at `PLATFORM_CICD_REF`.
- Validate Create and Update accept a schedule name, five-field cron recurrence, IANA time zone, and min/desired capacity.
- Validate Delete accepts only the scheduled action name and deletes only that action.
- Validate the helper reads the ASG name from the Terraform-managed SSM identity parameter and verifies exactly one ASG exists.
- Validate capacity inputs are non-negative integers and satisfy min <= desired <= Terraform-managed ASG max_size; the helper must never modify max_size.
- Validate cron recurrence has exactly five fields and timezone uses an IANA-style name.
- Validate Create refuses an existing scheduled-action name, Update refuses a missing name, and both use PutScheduledUpdateGroupAction after the precondition check.
- Validate the helper prints the created/updated action and confirms deletion by listing scheduled actions.
- Validate the jobs share the ASG resource group with Target Tracking and other ASG-changing jobs.
- Validate the runner IAM example includes DescribeAutoScalingGroups, DescribeScheduledActions, PutScheduledUpdateGroupAction, DeleteScheduledAction, and SSM identity read permissions.
- Validate Terraform does not declare an aws_autoscaling_schedule resource; GitLab CI/CD is the sole owner of scheduled actions.


## Dedicated ASG health-agent checks

- Validate the AMI includes the unprivileged `ecp-health-agent.service`, Python runtime, and health-agent script.
- Validate `GET /health/ready` returns 503 when active-slot state is absent, malformed, or points to an unreachable/non-ready app.
- Validate only the active slot is probed; a stopped passive container must not affect the response.
- Validate the dedicated health TG uses port 9000 and `/health/ready`, is referenced by an internal ALB listener rule, and is attached to the ASG.
- Validate instance Security Group ingress for port 9000 references only the internal ALB Security Group; no public CIDR may reach it.
- Validate the ASG remains `HealthCheckType=EC2` while the four application TGs remain attached to the ASG.
- Do not enable ELB health checks or set `ASG_BOOTSTRAP_RECONCILIATION_READY=true` until application-TG registration is decoupled from ASG attachment and boot-time reconciliation/lifecycle behavior has been implemented and tested.
