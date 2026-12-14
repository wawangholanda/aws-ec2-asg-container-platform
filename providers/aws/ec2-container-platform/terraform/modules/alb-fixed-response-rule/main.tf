resource "aws_lb_listener_rule" "this" {
  listener_arn = var.listener_arn
  priority     = var.priority

  action {
    type = "fixed-response"

    fixed_response {
      content_type = var.content_type
      message_body = var.message_body
      status_code  = tostring(var.status_code)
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
}
