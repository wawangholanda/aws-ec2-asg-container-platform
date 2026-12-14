resource "aws_lb_target_group" "this" {
  #checkov:skip=CKV_AWS_378:HTTP is the intentional default for ALB-to-target traffic inside private subnets; target ingress is restricted to ALB security groups. Set protocol=HTTPS where the application supports end-to-end TLS.
  name                 = var.name
  port                 = var.port
  protocol             = var.protocol
  vpc_id               = var.vpc_id
  target_type          = var.target_type
  deregistration_delay = var.deregistration_delay

  health_check {
    enabled             = true
    path                = var.health_check_path
    protocol            = var.health_check_protocol
    matcher             = var.health_check_matcher
    interval            = var.health_check_interval
    timeout             = var.health_check_timeout
    healthy_threshold   = var.healthy_threshold
    unhealthy_threshold = var.unhealthy_threshold
  }

  tags = merge(var.tags, { Name = var.name })
}
