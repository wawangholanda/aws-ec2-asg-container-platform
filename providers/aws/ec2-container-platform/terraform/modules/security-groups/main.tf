#tfsec:ignore:aws-ec2-no-public-ingress-sgr This security group belongs only to the internet-facing ALB; ingress is limited to configured listener ports and application instances are not public.
resource "aws_security_group" "public_alb" {
  #checkov:skip=CKV2_AWS_5:This SG is attached to the public ALB through the reusable ALB module; Checkov does not resolve the SG ID passed through module outputs.
  name        = "${var.name}-public-alb-sg"
  description = "Public ALB ingress; egress only to application targets."
  vpc_id      = var.vpc_id
  egress      = []

  dynamic "ingress" {
    for_each = var.public_ingress_ports
    content {
      description = "Public ALB listener port ${ingress.value}"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = var.public_ingress_cidrs
    }
  }

  tags = merge(var.tags, { Name = "${var.name}-public-alb-sg" })
}

resource "aws_security_group" "internal_alb" {
  #checkov:skip=CKV2_AWS_5:This SG is attached to the internal ALB through the reusable ALB module; Checkov does not resolve the SG ID passed through module outputs.
  name        = "${var.name}-internal-alb-sg"
  description = "Internal ALB ingress from approved VPC clients; egress only to application targets."
  vpc_id      = var.vpc_id
  egress      = []

  dynamic "ingress" {
    for_each = var.internal_ingress_ports
    content {
      description = "Internal ALB listener port ${ingress.value}"
      from_port   = ingress.value
      to_port     = ingress.value
      protocol    = "tcp"
      cidr_blocks = var.internal_ingress_cidrs
    }
  }

  tags = merge(var.tags, { Name = "${var.name}-internal-alb-sg" })
}

resource "aws_security_group" "instances" {
  #checkov:skip=CKV2_AWS_5:This SG is attached to the ASG launch template through module outputs; Checkov does not resolve the cross-module SG reference.
  name        = "${var.name}-instances-sg"
  description = "Application ports accessible only from the platform ALBs."
  vpc_id      = var.vpc_id
  egress      = []

  tags = merge(var.tags, { Name = "${var.name}-instances-sg" })
}

locals {
  alb_sources = [
    aws_security_group.public_alb.id,
    aws_security_group.internal_alb.id
  ]

  app_ingress_rules = {
    for pair in setproduct(local.alb_sources, var.app_ports) :
    "${pair[0]}-${pair[1]}" => {
      source_security_group_id = pair[0]
      port                     = pair[1]
    }
  }

  instance_egress_rule_map = {
    for index, rule in var.instance_egress_rules : tostring(index) => rule
  }
}

resource "aws_vpc_security_group_ingress_rule" "application_from_albs" {
  for_each = local.app_ingress_rules

  security_group_id            = aws_security_group.instances.id
  referenced_security_group_id = each.value.source_security_group_id
  from_port                    = each.value.port
  to_port                      = each.value.port
  ip_protocol                  = "tcp"
  description                  = "Application port ${each.value.port} from ALB"
}

resource "aws_vpc_security_group_ingress_rule" "health_agent_from_internal_alb" {
  security_group_id            = aws_security_group.instances.id
  referenced_security_group_id = aws_security_group.internal_alb.id
  from_port                    = var.health_agent_port
  to_port                      = var.health_agent_port
  ip_protocol                  = "tcp"
  description                  = "ASG health agent port from internal ALB only"
}

resource "aws_vpc_security_group_egress_rule" "public_alb_to_instances" {
  for_each = toset(var.app_ports)

  security_group_id            = aws_security_group.public_alb.id
  referenced_security_group_id = aws_security_group.instances.id
  from_port                    = each.value
  to_port                      = each.value
  ip_protocol                  = "tcp"
  description                  = "Public ALB to application target port ${each.value}"
}

resource "aws_vpc_security_group_egress_rule" "internal_alb_to_instances" {
  for_each = toset(var.app_ports)

  security_group_id            = aws_security_group.internal_alb.id
  referenced_security_group_id = aws_security_group.instances.id
  from_port                    = each.value
  to_port                      = each.value
  ip_protocol                  = "tcp"
  description                  = "Internal ALB to application target port ${each.value}"
}

resource "aws_vpc_security_group_egress_rule" "internal_alb_to_health_agent" {
  security_group_id            = aws_security_group.internal_alb.id
  referenced_security_group_id = aws_security_group.instances.id
  from_port                    = var.health_agent_port
  to_port                      = var.health_agent_port
  ip_protocol                  = "tcp"
  description                  = "Internal ALB to dedicated health agent"
}

resource "aws_vpc_security_group_egress_rule" "instance_egress" {
  for_each = local.instance_egress_rule_map

  security_group_id            = aws_security_group.instances.id
  cidr_ipv4                    = each.value.cidr_ipv4
  referenced_security_group_id = each.value.referenced_security_group_id
  from_port                    = each.value.from_port
  to_port                      = each.value.to_port
  ip_protocol                  = each.value.ip_protocol
  description                  = each.value.description
}
