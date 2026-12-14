output "vpc_id" { value = module.network.vpc_id }
output "public_subnet_ids" { value = module.network.public_subnet_ids }
output "private_subnet_ids" { value = module.network.private_subnet_ids }
output "public_alb_dns_name" { value = module.public_alb.dns_name }
output "internal_alb_dns_name" { value = module.internal_alb.dns_name }
output "autoscaling_group_name" { value = module.autoscaling_group.name }
output "app_parameter_names" {
  description = "Standardized application parameter paths. Create env values manually as SecureString."
  value       = local.app_parameter_names
}
output "asg_parameter_names" {
  description = "ASG metadata parameter paths created by the reusable ASG SSM module."
  value       = module.asg_parameters.parameter_names
}

output "application_target_group_arns" {
  description = "Public and Internal Blue/Green application target group ARNs plus the dedicated ASG Health Target Group."
  value = {
    public_blue    = module.public_blue_tg.arn
    public_green   = module.public_green_tg.arn
    internal_blue  = module.internal_blue_tg.arn
    internal_green = module.internal_green_tg.arn
    health         = module.asg_health_tg.arn
  }
}

output "health_agent_listener_rule_arn" {
  description = "Internal-only listener rule associating the dedicated ASG health target group with the internal ALB."
  value       = module.internal_health.arn
}

output "listener_rule_arns" {
  description = "Listener rule ARNs used by GitLab CI/CD for coordinated routing."
  value = {
    public_staging      = module.public_staging.arn
    internal_staging    = module.internal_staging.arn
    public_production   = module.public_forward.arn
    internal_production = module.internal_forward.arn
  }
}

output "production_deployment_state_parameter_name" {
  description = "Atomic SSM deployment pointer containing active slot, image reference, and release version."
  value       = aws_ssm_parameter.deployment_state.name
}
