resource "aws_autoscaling_group" "this" {
  name                      = var.name
  min_size                  = var.min_size
  desired_capacity          = var.desired_capacity
  max_size                  = var.max_size
  vpc_zone_identifier       = var.subnet_ids
  target_group_arns         = var.target_group_arns
  health_check_type         = var.health_check_type
  health_check_grace_period = var.health_check_grace_period
  wait_for_capacity_timeout = var.wait_for_capacity_timeout
  capacity_rebalance        = var.capacity_rebalance
  protect_from_scale_in     = var.protect_from_scale_in

  launch_template {
    id      = var.launch_template_id
    version = var.launch_template_version
  }

  dynamic "tag" {
    for_each = var.tags
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  # GitLab CI/CD owns runtime capacity and the active Launch Template version.
  # Terraform creates the initial ASG configuration but must not revert
  # operational changes made by the approved CI/CD jobs.
  lifecycle {
    ignore_changes = [
      min_size,
      desired_capacity,
      launch_template[0].version,
      health_check_type
    ]
  }
}
