# Example: create a new VPC

This example composes the reusable modules in `terraform/modules` to create a self-contained EC2 container platform in a new VPC. The network module validates the VPC CIDR syntax and requires one unique, syntactically valid public and private subnet CIDR per selected Availability Zone. Review the chosen CIDRs for containment within the VPC range and for overlap before applying.

## Backend initialization

This root uses an S3 backend with native S3 lockfile support. Copy `backend.hcl.example` to an untracked `backend.hcl`, set the approved state bucket and the exact testing key below, then initialize:

```sh
cp backend.hcl.example backend.hcl
terraform init -backend-config=backend.hcl
```

Do not use a local state file or reuse a customer/production key. CI validation initializes with `-backend=false` and does not contact AWS.

## Testing state boundary

This is the mandatory isolated-network path for the proposal's end-to-end infrastructure test. Give it a dedicated S3 backend key, separate from every production/customer state. Never copy or migrate this state into the existing-VPC production root.

Suggested key:

```text
ec2-container-platform/testing/new-vpc/terraform.tfstate
```

The test root owns the VPC and network resources it creates. Its state must never contain customer production resources. See [the network ownership contract](../../NETWORK_OWNERSHIP.md) for the accepted ownership and import policy.

## What it creates

- VPC with two public and two private subnets across two Availability Zones
- Internet Gateway and an optional single NAT Gateway
- Public and internal Application Load Balancers
- Public/internal Blue and Green application target groups, a dedicated ASG Health Target Group, and an internal-only health listener rule
- ALB and instance security groups
- EC2 IAM role/profile with SSM access scoped to this service's environment parameters
- Launch Template and Auto Scaling Group attached only to the dedicated Health Target Group; the boot reconciler registers the four application target groups explicitly
- Initial ASG metadata parameters through the reusable `asg-parameters` module

The initial listener weights send traffic to Blue (100/0). Maintenance rules match only reserved example hostnames and do not affect ordinary requests.

The network module creates one NAT Gateway in the first public subnet when `enable_nat_gateway = true`. This keeps the example simpler and cheaper than one NAT Gateway per AZ, but private-subnet internet egress depends on that single AZ/NAT path. For higher availability, use a reviewed multi-AZ NAT design. If NAT is disabled, the module does not add a private default route; provide the required VPC endpoints or another approved egress path before expecting private instances to download packages, pull images, or reach external services.

## SSM Parameter Store layout

The example uses the shared namespace:

`/ec2-container-platform/services/{service_name}`

With the default `service_name`, the application paths are:

| Parameter | Purpose | Owner |
|---|---|---|
| `staging/app/env` | Complete staging environment file | Manual SecureString |
| `staging/app/image` | Staging container image reference | CI/CD |
| `staging/app/version` | Staging release version | CI/CD |
| `production/app/env` | Complete production environment file | Manual SecureString |
| `production/app/image` | Production container image reference | CI/CD |
| `production/app/version` | Legacy production metadata; not authoritative for boot | CI/CD |
| `deployment/state` | Atomic JSON pointer: schema version, active slot, immutable image digest, release version, update time | CI/CD after successful paired production routing |

Terraform deliberately does not create placeholder environment values and does not manage their contents. Create each `env` parameter manually as a `SecureString`, pasting the complete environment file as one parameter value. Do not put secrets in Terraform variables, tfvars files, source control, or Terraform state.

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
| `registry-auth` | JSON `{ "username": "...", "password": "..." }` Harbor robot credentials | Manual SecureString |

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

## CIDR preflight

Before Terraform planning, run the offline CIDR/AZ consistency check:

```sh
python3 scripts/preflight_network_cidrs.py \
  --vpc-cidr 10.40.0.0/16 \
  --availability-zones ap-southeast-3a,ap-southeast-3b \
  --public-subnet-cidrs 10.40.1.0/24,10.40.2.0/24 \
  --private-subnet-cidrs 10.40.11.0/24,10.40.12.0/24
```

The helper uses Python's standard library only. It checks IPv4 CIDR syntax, strict containment within the VPC range, overlap across all public/private subnet ranges, unique AZ names, and one public/private subnet CIDR per AZ. It does not query AWS or verify that the named AZs are available in the selected account/region.

## Usage

1. Copy `terraform.tfvars.example` to `terraform.tfvars`.
2. Set `service_name`, a valid ARM64 `ami_id`, and review VPC CIDRs and NAT Gateway settings.
3. Run Terraform from this directory:

```sh
terraform init
terraform fmt -recursive
terraform validate
terraform plan
terraform apply
```

4. Create the staging and production `app/env` SecureString parameters manually using the paths printed in `app_parameter_names`.
5. Use the `asg_parameter_names` output and `autoscaling_group_name` output when configuring the CI/CD consumer.

Inspect the plan before applying. This example creates billable resources; a NAT Gateway and two ALBs can incur ongoing charges. Destroy the test stack when finished with `terraform destroy`.

## Notes

- HTTP listeners keep the demonstration focused; add HTTPS listeners, ACM certificates, DNS, logging, WAF, and production hardening before real workloads.
- ASG health checks use EC2 initially so an instance is not replaced before the application is deployed. Consider ELB health checks after reliable boot-time application reconciliation is implemented.
- Local module paths make this example work inside this repository. Consumer repositories should call modules using a pinned Git ref or release tag.
