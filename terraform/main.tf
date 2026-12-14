locals {
  resource_name = "${var.name_prefix}-${var.environment}"
  common_tags = merge(var.tags, {
    Project     = var.name_prefix
    Environment = var.environment
    ManagedBy   = "Terraform"
  })
}

resource "aws_autoscaling_group" "this" {
  name                      = local.resource_name
  min_size                  = var.min_size
  desired_capacity          = var.desired_capacity
  max_size                  = var.max_size
  vpc_zone_identifier       = var.subnet_ids
  health_check_type         = "ELB"
  health_check_grace_period = var.health_check_grace_period

  # Blue/Green application groups receive application traffic.
  # The dedicated health group is included for ASG ELB health evaluation.
  target_group_arns = [
    var.blue_target_group_arn,
    var.green_target_group_arn,
    var.health_check_target_group_arn
  ]

  launch_template {
    id      = var.launch_template_id
    version = var.launch_template_version
  }

  dynamic "tag" {
    for_each = local.common_tags
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    # Capacity can be managed by an approved scaling policy or operational workflow.
    # Remove/adjust this rule if Terraform should own desired capacity continuously.
    ignore_changes = [desired_capacity]
  }
}
