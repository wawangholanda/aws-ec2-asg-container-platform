# ASG SSM parameters

Creates the initial non-secret Parameter Store metadata used by the operational ASG pipeline.

The module expects a service-level prefix such as:

`/ec2-container-platform/services/my-service`

It creates the following hierarchy:

| Parameter suffix | Initial owner | Ongoing owner |
|---|---|---|
| `asg/identity/auto_scaling_group_name` | Terraform | Terraform |
| `asg/identity/launch_template_id` | Terraform | Terraform |
| `asg/launch_template/version` | Terraform | CI/CD |
| `asg/launch_template/ami_id` | Terraform | CI/CD |
| `asg/launch_template/instance_type` | Terraform | CI/CD |
| `asg/capacity/min_size` | Terraform | Terraform |
| `asg/capacity/max_size` | Terraform | Terraform |
| `asg/capacity/desired_capacity` | Terraform | CI/CD |

CI/CD-owned values are initialized by Terraform and use `ignore_changes` so later Terraform applies do not revert operational updates.

Health status, instance refresh progress, target health, and suspended ASG processes are runtime state. Read those from AWS APIs rather than duplicating them in Parameter Store.

All parameters use type `String`; none contain secrets or application environment values.
