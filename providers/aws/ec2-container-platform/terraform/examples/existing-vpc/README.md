# Example: use an existing VPC

This example composes the reusable EC2 container platform modules while treating the VPC and subnet IDs as externally managed inputs. This is the reference pattern for customer production environments with an established network.

## Ownership boundary

The customer remains the owner/operator of the VPC and shared network. This example does not create, import, modify, or destroy the VPC, subnets, Internet Gateway, route tables, NAT Gateway, VPC endpoints, DNS, NACLs, or shared security controls. It consumes the approved VPC and subnet IDs and creates only platform-layer resources.

Do not import customer shared networking into the platform Terraform state. Import is an exception for dedicated platform resources only, and requires explicit customer approval, proof that no other state owns the resource, configuration reconciliation, and a reviewed no-surprise plan. See [the network ownership contract](../../NETWORK_OWNERSHIP.md).

## What it creates

- Public and internal ALBs in the supplied public/private subnets
- Four Blue/Green application target groups, one dedicated ASG Health Target Group, and listener rules associating all five groups with the appropriate ALBs
- Dedicated security groups for the ALBs and application instances
- EC2 IAM role/profile with SSM access scoped to this service's environment parameters
- Launch Template and Auto Scaling Group in the supplied private subnets; the ASG attaches only the dedicated Health Target Group, while the boot reconciler registers the four application groups
- Initial ASG metadata parameters through the reusable `asg-parameters` module

## What it does not manage

The supplied network remains externally managed. Ensure the existing network has working routes and DNS support. The public ALB needs at least two public subnets in distinct Availability Zones. Private subnets must have the egress/connectivity required by instance bootstrap and the application.

Terraform variable validation enforces at least two unique subnet IDs in each list. Read-only VPC/subnet data lookups now enforce that every supplied subnet belongs to the selected VPC, that public and private lists each span at least two Availability Zones, and that the lists do not overlap. These checks run when Terraform reads the live data sources; they do not modify customer networking. Also verify public subnet route tables have an Internet Gateway route and private subnets have the egress/connectivity required by instance bootstrap and the application. Do not interpret successful `terraform validate` as proof of these live network properties.

## Backend initialization

This root uses an S3 backend with native S3 lockfile support. Copy `backend.hcl.example` to an untracked `backend.hcl`, then set the approved customer/environment-specific state key before initialization:

```sh
cp backend.hcl.example backend.hcl
terraform init -backend-config=backend.hcl
```

Do not reuse the new-VPC testing key or the customer's network Terraform state. CI validation initializes with `-backend=false` and does not contact AWS.

## State isolation

Use a dedicated S3 backend key for each customer and environment. Do not reuse or migrate the new-VPC testing state into this root, and do not share this state with the customer's network Terraform state. The platform state must contain only resources explicitly owned by this platform deployment.

Suggested pattern:

```text
ec2-container-platform/production/<customer>/<environment>/terraform.tfstate
```

## SSM Parameter Store layout

The example uses the shared namespace:

`/ec2-container-platform/services/{service_name}`

| Parameter | Purpose | Owner |
|---|---|---|
| `staging/app/env` | Complete staging environment file | Manual SecureString |
| `staging/app/image` | Staging container image reference | CI/CD |
| `staging/app/version` | Staging release version | CI/CD |
| `production/app/env` | Complete production environment file | Manual SecureString |
| `production/app/image` | Production container image reference | CI/CD |
| `production/app/version` | Legacy production metadata; not authoritative for boot | CI/CD |
| `deployment/state` | Atomic JSON pointer: schema version, active slot, immutable image digest, release version, update time | CI/CD after successful paired production routing |

Terraform does not create placeholder environment values and does not manage their contents. Create each `env` parameter manually as a `SecureString`, pasting the complete environment file as one parameter value. Do not put secrets in Terraform variables, tfvars files, source control, or Terraform state.

The EC2 instance role can read the service's staging/production `app/env` parameters, the atomic `deployment/state` pointer, and `runtime/*` configuration parameters. It can register/deregister the four application target groups; ASG automatically manages membership in the dedicated Health Target Group. If the environment parameters use a customer-managed KMS key, provide its ARN through `kms_key_arns`; the default AWS-managed SSM key does not require that input.

## Shared runtime configuration

Terraform also creates non-secret `String` parameters below `{service_path}/runtime`:

| Parameter suffix | Purpose | Owner |
|---|---|---|
| `blue-port` | Blue host port used by both Blue Target Groups | Terraform |
| `green-port` | Green host port used by both Green Target Groups | Terraform |
| `container-port` | Application listening port inside the container | Terraform |
| `health-check-path` | Application readiness endpoint probed by the agent | Terraform |
| `health-agent-port` | Dedicated Health Agent listener port | Terraform |
| `health-agent-path` | Dedicated Health Agent endpoint | Terraform |
| `public-blue-target-group-arn` / `public-green-target-group-arn` | Public application target group ARNs used by the boot/deployment scripts | Terraform |
| `internal-blue-target-group-arn` / `internal-green-target-group-arn` | Internal application target group ARNs used by the boot/deployment scripts | Terraform |
| `health-target-group-arn` | Dedicated Health Target Group ARN used by the guarded ASG ELB health transition | Terraform |
| `registry-auth` | JSON Harbor robot credentials | Manual SecureString |

The port values are configurable Terraform inputs; example defaults are not platform constraints. The same Blue/Green host-port values configure the four application Target Groups and instance security-group rules. The dedicated Health Target Group uses the Health Agent port and path. Its internal ALB listener association uses the reserved host `ecp-health.internal.invalid`. Before a candidate container starts, the EC2 deployment script reads the parameters, selects the port for the requested slot, and passes the values to Docker Compose. It also renders the Health Agent systemd environment file from these values. The GitLab pipeline and Compose definition do not contain application-specific Blue/Green port numbers.

## ASG metadata

Terraform creates the initial metadata under `{service_path}/asg`:

| Parameter suffix | Initial owner | Ongoing owner |
|---|---|---|
| `identity/auto_scaling_group_name` | Terraform | Terraform |
| `identity/launch_template_id` | Terraform | Terraform |
| `launch_template/version` | Terraform | CI/CD |
| `launch_template/ami_id` | Terraform | CI/CD |
| `launch_template/instance_type` | Terraform | CI/CD |
| `capacity/min_size` | Terraform | Terraform |
| `capacity/max_size` | Terraform | Terraform |
| `capacity/desired_capacity` | Terraform | CI/CD |

The default initial compute configuration is Graviton ARM64 `t4g.small`, with ASG minimum 1, desired 1, and maximum 2. Terraform initially sets `HealthCheckType=EC2`; after the first successful production deployment and validation of the boot reconciler, the guarded `configure_asg` job may switch the ASG to `ELB`. The ASG is attached only to the dedicated active-production Health Target Group, so stopped passive slots cannot make healthy instances fail ASG health checks. These are example defaults and can be overridden through Terraform variables. Supply an ARM64 AMI compatible with the selected instance type.

Terraform initializes the CI/CD-owned SSM values and ignores subsequent value changes. The ASG module also ignores operational desired-capacity and Launch Template version changes. The pipeline must update the ASG through AWS CLI and then update the matching SSM metadata. Runtime health, instance status, and Instance Refresh progress must be read from AWS APIs rather than mirrored into SSM.

## Existing-network preflight

Run the read-only subnet ownership/AZ check before Terraform planning:

```sh
python3 scripts/preflight_existing_vpc.py \
  --region ap-southeast-3 \
  --vpc-id vpc-xxxxxxxx \
  --public-subnet-ids subnet-public-a,subnet-public-b \
  --private-subnet-ids subnet-private-a,subnet-private-b
```

The helper uses only `ec2:DescribeSubnets`. It verifies that the supplied IDs are unique and disjoint, all subnets belong to the selected VPC, and public and private subnet groups each span at least two AZs. It does not inspect route-table associations or prove Internet Gateway/NAT/VPC-endpoint reachability; those remain explicit network-review tasks. The helper is a preflight gate, not a replacement for reviewing the Terraform plan.

## Usage

1. Copy `terraform.tfvars.example` to `terraform.tfvars`.
2. Set `service_name`, the existing VPC ID, public/private subnet IDs, approved internal ingress CIDRs, and a valid ARM64 `ami_id`.
3. Confirm the supplied public subnets are public and in distinct Availability Zones. Confirm private subnets have the required outbound connectivity.
4. Run Terraform from this directory:

```sh
terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
```

5. Create the staging and production `app/env` SecureString parameters manually using the paths printed in `app_parameter_names`.
6. Use the `asg_parameter_names` output and `autoscaling_group_name` output when configuring the CI/CD consumer.

Inspect the plan carefully. It should create platform resources in the supplied VPC but must not propose replacement or deletion of the VPC or subnets. This example creates billable ALBs and other resources; destroy the stack when finished.

## Notes

- Initial listener weights route to Blue (100/0). Maintenance rules match only reserved example hostnames.
- HTTP listeners are for demonstration only. Add HTTPS, ACM, DNS, logging, WAF, and production hardening before real workloads.
- The Packer AMI installs a systemd boot reconciler. It reads the single `deployment/state` JSON pointer, fetches production environment and Harbor credentials from SSM SecureString parameters, starts the active slot, registers application target groups, verifies readiness, writes the Health Agent marker, and only then reports ready.
- Create `runtime/registry-auth` manually as a SecureString containing JSON with `username` and `password` fields. Use a least-privilege Harbor robot account. Never put the credentials in Git, Terraform variables, user data, or SSM Run Command text.
- ASG health checks use EC2 initially. The guarded `configure_asg` job enables ELB health only after `ASG_BOOTSTRAP_RECONCILIATION_READY=true` and a valid production deployment state exists.
- Production image references in `deployment/state` are immutable registry digests, not mutable tags. The GitLab build job exports the pushed digest and staging/production deploy the same digest.
- Local module paths make this example executable from this repository. Consumer repositories should use a pinned Git ref or release tag.
