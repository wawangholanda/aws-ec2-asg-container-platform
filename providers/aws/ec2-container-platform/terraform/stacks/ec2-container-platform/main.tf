terraform {
  required_version = ">= 1.10.0"
  backend "s3" {}
  required_providers {
    aws     = { source = "hashicorp/aws", version = "~> 5.0" }
    archive = { source = "hashicorp/archive", version = "~> 2.7" }
  }
}

provider "aws" { region = var.aws_region }

data "aws_caller_identity" "current" {}

data "aws_subnet" "public" {
  for_each = toset(var.public_subnet_ids)
  id       = each.value
}

data "aws_subnet" "private" {
  for_each = toset(var.private_subnet_ids)
  id       = each.value
}

data "aws_vpc" "selected" {
  id = var.vpc_id

  lifecycle {
    precondition {
      condition = alltrue(concat(
        [for subnet in values(data.aws_subnet.public) : subnet.vpc_id == var.vpc_id],
        [for subnet in values(data.aws_subnet.private) : subnet.vpc_id == var.vpc_id]
      ))
      error_message = "Every supplied public and private subnet must belong to var.vpc_id."
    }

    precondition {
      condition     = length(distinct([for subnet in values(data.aws_subnet.public) : subnet.availability_zone])) >= 2
      error_message = "Public ALB subnets must span at least two distinct Availability Zones."
    }

    precondition {
      condition     = length(distinct([for subnet in values(data.aws_subnet.private) : subnet.availability_zone])) >= 2
      error_message = "Private application subnets must span at least two distinct Availability Zones."
    }

    precondition {
      condition     = length(setintersection(toset(var.public_subnet_ids), toset(var.private_subnet_ids))) == 0
      error_message = "A subnet ID cannot be assigned to both public and private subnet lists."
    }
  }
}

locals {
  tags = merge(var.tags, {
    ManagedBy = "Terraform"
    Service   = var.service_name
  })
  parameter_path_prefix = "/ec2-container-platform/services/${var.service_name}"

  app_parameter_names = {
    staging_env        = "${local.parameter_path_prefix}/staging/app/env"
    staging_image      = "${local.parameter_path_prefix}/staging/app/image"
    staging_version    = "${local.parameter_path_prefix}/staging/app/version"
    production_env     = "${local.parameter_path_prefix}/production/app/env"
    production_image   = "${local.parameter_path_prefix}/production/app/image"
    production_version = "${local.parameter_path_prefix}/production/app/version"
  }

  app_env_parameter_arn          = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/*/app/env"
  staging_env_parameter_arn      = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/staging/app/env"
  production_env_parameter_arn   = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/production/app/env"
  runtime_config_parameter_arn   = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/runtime/*"
  production_app_parameter_arn   = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/production/app/*"
  deployment_state_parameter_arn = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/deployment/state"
  registry_auth_parameter_arn    = "arn:aws:ssm:${var.aws_region}:${data.aws_caller_identity.current.account_id}:parameter/ec2-container-platform/services/${var.service_name}/runtime/registry-auth"
}

# Existing VPC and subnets are inputs; this example does not create or destroy them.
#tfsec:ignore:aws-s3-enable-bucket-logging The module logs its primary bucket to a separate terminal audit bucket; the terminal destination must not recursively log to itself.
module "alb_access_logs" {
  source     = "../../modules/alb-access-logs"
  name       = var.name
  aws_region = var.aws_region
  tags       = local.tags
}

data "aws_iam_policy_document" "alb_access_logs" {
  statement {
    sid     = "AllowELBLogDelivery"
    effect  = "Allow"
    actions = ["s3:PutObject"]
    resources = [
      "${module.alb_access_logs.bucket_arn}/public/AWSLogs/${data.aws_caller_identity.current.account_id}/*",
      "${module.alb_access_logs.bucket_arn}/internal/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
    ]

    principals {
      type        = "Service"
      identifiers = ["logdelivery.elasticloadbalancing.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = ["arn:aws:elasticloadbalancing:${var.aws_region}:${data.aws_caller_identity.current.account_id}:loadbalancer/*"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_s3_bucket_policy" "alb_access_logs" {
  bucket = module.alb_access_logs.bucket_name
  policy = data.aws_iam_policy_document.alb_access_logs.json
}

module "security_groups" {
  source                 = "../../modules/security-groups"
  name                   = var.name
  vpc_id                 = var.vpc_id
  public_ingress_cidrs   = var.public_ingress_cidrs
  public_ingress_ports   = var.public_alb_certificate_arn == null ? [80] : [80, 443]
  internal_ingress_cidrs = var.internal_ingress_cidrs
  internal_ingress_ports = var.internal_alb_certificate_arn == null ? [80] : [80, 443]
  app_ports              = distinct([var.blue_port, var.green_port])
  health_agent_port      = var.health_agent_port
  tags                   = local.tags
}
#tfsec:ignore:aws-elb-alb-not-public This is the explicitly internet-facing public frontend ALB; the paired internal ALB remains private and the target instances have no public IPs.
module "public_alb" {
  source                     = "../../modules/alb"
  name                       = "${var.name}-public"
  internal                   = false
  subnet_ids                 = var.public_subnet_ids
  security_group_ids         = [module.security_groups.public_alb_security_group_id]
  access_logs_bucket         = module.alb_access_logs.bucket_name
  access_logs_prefix         = "public"
  waf_web_acl_arn            = var.public_alb_waf_web_acl_arn
  certificate_arn            = var.public_alb_certificate_arn
  enable_deletion_protection = true
  tags                       = local.tags
  depends_on                 = [aws_s3_bucket_policy.alb_access_logs]
}
module "internal_alb" {
  source                     = "../../modules/alb"
  name                       = "${var.name}-internal"
  internal                   = true
  subnet_ids                 = var.private_subnet_ids
  security_group_ids         = [module.security_groups.internal_alb_security_group_id]
  access_logs_bucket         = module.alb_access_logs.bucket_name
  access_logs_prefix         = "internal"
  certificate_arn            = var.internal_alb_certificate_arn
  enable_deletion_protection = true
  tags                       = local.tags
  depends_on                 = [aws_s3_bucket_policy.alb_access_logs]
}

module "public_blue_tg" {
  source            = "../../modules/target-group"
  name              = "${var.name}-pub-blue"
  vpc_id            = var.vpc_id
  port              = var.blue_port
  health_check_path = var.health_check_path
  tags              = local.tags
}
module "public_green_tg" {
  source            = "../../modules/target-group"
  name              = "${var.name}-pub-green"
  vpc_id            = var.vpc_id
  port              = var.green_port
  health_check_path = var.health_check_path
  tags              = local.tags
}
module "internal_blue_tg" {
  source            = "../../modules/target-group"
  name              = "${var.name}-int-blue"
  vpc_id            = var.vpc_id
  port              = var.blue_port
  health_check_path = var.health_check_path
  tags              = local.tags
}
module "internal_green_tg" {
  source            = "../../modules/target-group"
  name              = "${var.name}-int-green"
  vpc_id            = var.vpc_id
  port              = var.green_port
  health_check_path = var.health_check_path
  tags              = local.tags
}

module "public_staging" {
  source              = "../../modules/alb-listener-rule"
  listener_arn        = module.public_alb.listener_arn
  priority            = 80
  host_header_values  = [var.public_staging_host_header]
  path_pattern_values = ["/*"]
  target_groups       = [{ arn = module.public_green_tg.arn, weight = 100 }]
  tags                = local.tags
}

module "public_maintenance" {
  source             = "../../modules/alb-fixed-response-rule"
  listener_arn       = module.public_alb.listener_arn
  priority           = 90
  host_header_values = ["maintenance.example.invalid"]
  message_body       = "Maintenance window"
  tags               = local.tags
}
module "public_forward" {
  source              = "../../modules/alb-listener-rule"
  listener_arn        = module.public_alb.listener_arn
  priority            = 100
  path_pattern_values = ["/*"]
  target_groups = [
    { arn = module.public_blue_tg.arn, weight = 100 },
    { arn = module.public_green_tg.arn, weight = 0 }
  ]
  tags = local.tags
}
module "asg_health_tg" {
  source                = "../../modules/target-group"
  name                  = "${var.name}-asg-health"
  vpc_id                = var.vpc_id
  port                  = var.health_agent_port
  health_check_path     = var.health_agent_path
  health_check_interval = 15
  health_check_timeout  = 5
  healthy_threshold     = 2
  unhealthy_threshold   = 3
  tags                  = local.tags
}

module "internal_health" {
  source              = "../../modules/alb-listener-rule"
  listener_arn        = module.internal_alb.listener_arn
  priority            = 70
  host_header_values  = ["ecp-health.internal.invalid"]
  path_pattern_values = [var.health_agent_path]
  target_groups       = [{ arn = module.asg_health_tg.arn, weight = 100 }]
  tags                = local.tags
}

module "internal_staging" {
  source              = "../../modules/alb-listener-rule"
  listener_arn        = module.internal_alb.listener_arn
  priority            = 80
  host_header_values  = [var.internal_staging_host_header]
  path_pattern_values = ["/*"]
  target_groups       = [{ arn = module.internal_green_tg.arn, weight = 100 }]
  tags                = local.tags
}

module "internal_maintenance" {
  source             = "../../modules/alb-fixed-response-rule"
  listener_arn       = module.internal_alb.listener_arn
  priority           = 90
  host_header_values = ["maintenance.internal.example.invalid"]
  message_body       = "Maintenance window"
  tags               = local.tags
}
module "internal_forward" {
  source              = "../../modules/alb-listener-rule"
  listener_arn        = module.internal_alb.listener_arn
  priority            = 100
  path_pattern_values = ["/*"]
  target_groups = [
    { arn = module.internal_blue_tg.arn, weight = 100 },
    { arn = module.internal_green_tg.arn, weight = 0 }
  ]
  tags = local.tags
}

module "instance_role" {
  source                  = "../../modules/iam-ec2-role"
  role_name               = "${var.name}-ec2-role"
  instance_profile_name   = "${var.name}-instance-profile"
  aws_region              = var.aws_region
  ssm_parameter_arns      = [local.app_env_parameter_arn, local.production_app_parameter_arn, local.runtime_config_parameter_arn, local.deployment_state_parameter_arn]
  elbv2_target_group_arns = [module.public_blue_tg.arn, module.public_green_tg.arn, module.internal_blue_tg.arn, module.internal_green_tg.arn]
  kms_key_arns            = var.kms_key_arns
  kms_parameter_arns      = [local.staging_env_parameter_arn, local.production_env_parameter_arn, local.registry_auth_parameter_arn]
  tags                    = local.tags
}
module "launch_template" {
  source                = "../../modules/launch-template"
  name                  = var.name
  ami_id                = var.ami_id
  instance_type         = var.instance_type
  instance_profile_name = module.instance_role.instance_profile_name
  security_group_ids    = [module.security_groups.instance_security_group_id]
  instance_name_tag     = "${var.name}-app"
  root_volume_size      = var.root_volume_size
  user_data             = var.user_data
  tags                  = local.tags
}
module "autoscaling_group" {
  source   = "../../modules/autoscaling-group"
  name     = "${var.name}-asg"
  min_size = var.asg_min_size
  # Initial capacity equals minimum standby. Later changes are ignored by the module lifecycle rule.
  desired_capacity = var.asg_desired_capacity
  max_size         = var.asg_max_size
  subnet_ids       = var.private_subnet_ids
  # Only the dedicated active-production health group participates in ASG ELB health.
  # The four application groups are registered by the boot reconciler so a passive
  # Blue/Green slot cannot cause an otherwise healthy EC2 instance to be replaced.
  target_group_arns       = [module.asg_health_tg.arn]
  launch_template_id      = module.launch_template.id
  launch_template_version = module.launch_template.latest_version
  # ELB health evaluates only the dedicated active-production Health TG.
  # Keep EC2 health until the first production state exists and the AMI reconciler is validated.
  health_check_type         = "EC2"
  health_check_grace_period = 900
  tags                      = local.tags
}

module "asg_termination_draining" {
  source   = "../../modules/asg-termination-draining"
  name     = var.name
  asg_name = module.autoscaling_group.name
  asg_arn  = module.autoscaling_group.arn
  target_group_arns = [
    module.public_blue_tg.arn,
    module.public_green_tg.arn,
    module.internal_blue_tg.arn,
    module.internal_green_tg.arn
  ]
  lambda_kms_key_arn         = var.lambda_kms_key_arn
  cloudwatch_log_kms_key_arn = var.cloudwatch_log_kms_key_arn
  tags                       = local.tags
}

# Runtime network/health configuration is owned by Terraform and consumed by
# GitLab CI, the EC2 deployment script, Docker Compose, and the health agent.
#checkov:skip=CKV2_AWS_34:Deployment state is a non-secret String pointer; secret application values are stored separately as SecureString.
resource "aws_ssm_parameter" "deployment_state" {
  #checkov:skip=CKV2_AWS_34:Deployment state is a non-secret String pointer; secret application values are stored separately as SecureString.
  #checkov:skip=CKV_AWS_337:This parameter is a non-secret String deployment pointer; secret values are stored separately as SecureString with a customer-managed KMS key.
  name        = "${local.parameter_path_prefix}/deployment/state"
  description = "Atomic production deployment pointer containing active_slot, image_ref, and version; runtime value is owned by GitLab CI/CD."
  type        = "String"
  value       = jsonencode({ schema_version = 1, active_slot = "blue", image_ref = "", version = "bootstrap", updated_at = "bootstrap" })
  overwrite   = true
  tags        = local.tags

  lifecycle {
    ignore_changes = [value]
  }
}

#checkov:skip=CKV2_AWS_34:Runtime ports, paths and target group ARNs are non-secret String configuration; secrets use SecureString.
resource "aws_ssm_parameter" "runtime_config" {
  #checkov:skip=CKV2_AWS_34:Runtime ports, paths and target group ARNs are non-secret String configuration; secrets use SecureString.
  #checkov:skip=CKV_AWS_337:These parameters contain non-secret ports, paths and target-group identifiers as String values; secret application environment values are stored separately as SecureString.
  for_each = {
    "blue-port"                       = tostring(var.blue_port)
    "green-port"                      = tostring(var.green_port)
    "container-port"                  = tostring(var.container_port)
    "health-check-path"               = var.health_check_path
    "health-agent-port"               = tostring(var.health_agent_port)
    "health-agent-path"               = var.health_agent_path
    "image-repository"                = var.image_repository
    "public-blue-target-group-arn"    = module.public_blue_tg.arn
    "public-green-target-group-arn"   = module.public_green_tg.arn
    "internal-blue-target-group-arn"  = module.internal_blue_tg.arn
    "internal-green-target-group-arn" = module.internal_green_tg.arn
    "health-target-group-arn"         = module.asg_health_tg.arn
  }

  name        = "${local.parameter_path_prefix}/runtime/${each.key}"
  description = "Shared EC2 container platform runtime configuration: ${each.key}"
  type        = "String"
  value       = each.value
  overwrite   = true
  tags        = local.tags
}

module "asg_parameters" {
  source = "../../modules/asg-parameters"

  parameter_path_prefix   = local.parameter_path_prefix
  auto_scaling_group_name = module.autoscaling_group.name
  launch_template_id      = module.launch_template.id
  launch_template_version = tostring(module.launch_template.latest_version)
  ami_id                  = var.ami_id
  instance_type           = var.instance_type
  min_size                = tostring(var.asg_min_size)
  max_size                = tostring(var.asg_max_size)
  desired_capacity        = tostring(var.asg_desired_capacity)
  tags                    = local.tags
}
