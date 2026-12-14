# Auto Scaling Group module

Creates one EC2 Auto Scaling Group using an existing Launch Template and private subnet IDs. It attaches exactly one dedicated active-production Health Target Group. The four public/internal Blue/Green application target groups are registered by the boot reconciler and deployment agent, not by the ASG. This prevents a stopped passive slot from influencing ASG ELB health.

The module sets `desired_capacity` when the ASG is first created, then ignores subsequent changes to that attribute. This leaves live desired capacity under EC2 Auto Scaling / scaling-policy control and prevents routine Terraform applies from resetting scale-out or scale-in activity. Minimum and maximum capacity remain managed by Terraform inputs. The ASG uses a pinned numeric Launch Template version (initially version `1`), not `$Latest` or `$Default`; the GitLab release pipeline creates later versions and updates the ASG to an explicit version. A concrete version is required for reliable Instance Refresh rollback.

The default health-check type is `EC2`. This prevents ASG replacement loops before the initial application deployment has started both slots. After the first production deployment, boot reconciliation and Health Agent readiness have been validated, the ASG may switch to `health_check_type = "ELB"`; the guarded CI job verifies that every InService instance is healthy in the single dedicated Health Target Group before changing the mode.

## Outputs

- `name`
- `arn`
- `min_size`
- `desired_capacity`
- `max_size`
