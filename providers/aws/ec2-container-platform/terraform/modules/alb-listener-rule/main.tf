resource "aws_lb_listener_rule" "this" {
  listener_arn = var.listener_arn
  priority     = var.priority

  action {
    type = "forward"

    forward {
      dynamic "target_group" {
        for_each = var.target_groups
        content {
          arn    = target_group.value.arn
          weight = target_group.value.weight
        }
      }
    }
  }

  dynamic "condition" {
    for_each = length(var.host_header_values) > 0 ? [var.host_header_values] : []
    content {
      host_header {
        values = condition.value
      }
    }
  }

  dynamic "condition" {
    for_each = length(var.path_pattern_values) > 0 ? [var.path_pattern_values] : []
    content {
      path_pattern {
        values = condition.value
      }
    }
  }

  tags = var.tags

  # Listener actions are changed by GitLab CI/CD during Blue/Green transitions.
  # Terraform creates the initial action but must not revert operational routing.
  lifecycle {
    ignore_changes = [action]
  }
}
