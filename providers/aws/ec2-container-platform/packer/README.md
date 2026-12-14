# Golden runtime AMI

This Packer template builds a clean Ubuntu 24.04 ARM64 or x86_64 runtime AMI. It does **not** snapshot a running application EC2 instance and does not bake application containers, application `.env` files, Harbor credentials, or runtime secrets into the image.

The AMI contains the host prerequisites used by the platform:

- Docker Engine and containerd
- Docker Compose v2 plugin (`docker compose`)
- Docker Buildx plugin
- AWS CLI
- jq, curl, unzip, and CA certificates
- AWS Systems Manager Agent enabled as a service; Packer fails the image build if its snap version is below 3.3.2746.0 (required for SSM ENV_VAR interpolation)
- A dedicated Health Agent and systemd boot-time deployment reconciler
- A root-owned `/usr/local/sbin/ecp-deploy` entrypoint with fixed deploy, migrate, health-sync and cleanup operations; the image repository allowlist is read from the service runtime SSM namespace. Migrations must match the candidate slot's deployed image digest/version, and cleanup verifies the instance is deregistered from both slot target groups before removing files.
- A systemd shutdown hook that deregisters manually managed application target groups

Application containers and configuration are still deployed/reconciled from the atomic SSM production deployment state after an EC2 launches. The AMI is a bootstrap optimization, not the source of truth. The boot reconciler registers the four application target groups, reads the active slot/image digest/version from one JSON parameter, obtains production environment and Harbor credentials from SSM SecureString parameters (including the exact `runtime/registry-auth` parameter ARN in the EC2 role KMS encryption-context allowlist), starts the active slot with Docker Compose, verifies both active-slot ALB target groups, and then marks the Health Agent ready.

## Required GitLab CI/CD variables

- `AWS_REGION`: target AWS region.
- `PACKER_SUBNET_ID`: a public subnet with a route to an Internet Gateway. The temporary builder instance needs outbound internet access to install packages and must be reachable by SSH from the GitLab runner.
- `PACKER_SECURITY_GROUP_ID`: pre-created, dedicated builder security group. Its inbound SSH rule must be restricted to the GitLab runner's fixed public egress IPv4 CIDR (ideally a single `/32`). Its egress must permit only the destinations required for package installation and image provisioning.
- `PACKER_KEYPAIR_NAME`: pre-created EC2 key pair name.
- `PACKER_PRIVATE_KEY_FILE`: path to a temporary private-key file materialized from a protected/masked GitLab CI variable. Create it with restrictive permissions (0600), never commit it, and delete it after the job.
- `SERVICE_NAME`: service identifier used in AMI tags and name.
- Optional `AMI_BUILD_INSTANCE_TYPE`: defaults to `t4g.small` for ARM64; set an x86_64-compatible type when `AMI_ARCHITECTURE=x86_64`.
- Optional `AMI_VALIDATE_INSTANCE_TYPE`: defaults to `t4g.small`.
- Optional `PACKER_VERSION`: defaults to `1.16.3`.

The builder security group and key pair are deliberately pre-created and reused. Packer must not create, delete, or mutate either resource. The GitLab job role should not receive `CreateSecurityGroup`, `DeleteSecurityGroup`, `AuthorizeSecurityGroupIngress`, `RevokeSecurityGroupIngress`, `CreateKeyPair`, or `DeleteKeyPair` permissions for this design.

The runner must use the dedicated policy template at `iam/policies/packer-ami-builder.json`. The Packer CLI is pinned to `1.16.3` and the Amazon plugin to exactly `1.8.3`; CI verifies the CLI archive against HashiCorp's published SHA256SUMS and runs `packer init` to resolve the pinned plugin. The policy now separates the EC2 RunInstances resource types and restricts source AMIs/snapshots to Canonical owner `099720109477`, the subnet, security group and key pair to supplied identifiers, ephemeral instance/network-interface/volume creation to Packer request tags and the approved subnet/VPC, instance type to `t4g.small` or `t3.small`, and stop/terminate/CreateImage plus failed-build volume/image/snapshot cleanup to Packer-owned tagged resources. Post-create AMI/snapshot metadata tags are separately scoped to tagged Packer images. The template explicitly disables force deregistration/deletion of pre-existing AMIs. It remains **NOT ATTACHABLE** until placeholders are replaced and the exact policy is checked with IAM Access Analyzer and an approved disposable-account build.

## Build and validation

The release pipeline runs this job after successful production deployment:

1. Installs a pinned Packer version and AWS CLI on the runner.
2. Initializes the exact Amazon plugin version and validates the Packer template without AWS credentials.
3. Launches a temporary builder EC2 from the latest Canonical Ubuntu 24.04 EBS/HVM image matching `AMI_ARCHITECTURE`, in the supplied subnet and pre-created security group.
4. Connects using the supplied pre-created key pair; no EC2 key pair or security group is created by Packer.
5. Installs and enables Docker, Docker Compose, Buildx, AWS CLI, and SSM Agent.
6. Installs the Health Agent, boot reconciler, shutdown target-deregistration service, and root-owned SSM deployment entrypoint/helpers plus the trusted Docker Compose file; the reconciler is enabled but does not execute during image creation.
7. Creates the AMI and waits until it is available.
8. Checks AMI state, architecture (matching `IMAGE_PLATFORM`), virtualization (`hvm`), root device (`ebs`), and compatibility with `AMI_VALIDATE_INSTANCE_TYPE`.
9. Exports `VALIDATED_AMI_ID`, `AMI_ARCHITECTURE`, and `AMI_NAME` as a dotenv artifact for the next pipeline stage.

The temporary Packer builder is not registered with the service ASG and is terminated by Packer after image creation. The builder instance, network interface and root volume receive the `ManagedBy=Packer` and `Platform=ec2-container-platform` tags used by the IAM policy. On a failed/cancelled build after AMI creation, the pinned plugin attempts to deregister that Packer-created AMI and delete its associated snapshots; the policy allows this only for resources carrying those ownership tags. Packer's orphan-volume cleanup is similarly limited to tagged builder volumes. The AMI is a clean host-runtime image; application release metadata is recorded separately in SSM by the deployment jobs.

## Network and security notes

Use a dedicated public subnet and a dedicated security group. The current IAM template permits only `t4g.small` for ARM64 or `t3.small` for x86_64; expand that allow-list only through a reviewed IAM policy change. The security group and subnet IDs, VPC ID, and key-pair name must be supplied as exact resource identifiers during AWS integration. The security group inbound rule must be limited to the runner's fixed egress IP; never use `0.0.0.0/0` for SSH. Keep outbound rules limited to required package repositories and endpoints. If the runner has no stable public egress address, use a private build runner or a different Packer connectivity design before enabling this job.

The private key must be stored only as a protected/masked CI secret and materialized for the duration of the job. Prefer a short-lived or tightly rotated key pair dedicated to AMI builds. No long-lived private key belongs in the repository or AMI.
