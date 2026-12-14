variable "aws_region" {
  description = "AWS region for this deployment."
  type        = string
}

variable "environment" {
  description = "Environment name used in resource naming."
  type        = string
}

variable "name_prefix" {
  description = "Short project or service prefix."
  type        = string
}

variable "launch_template_id" {
  description = "ID of an existing EC2 Launch Template."
  type        = string
}

variable "launch_template_version" {
  description = "Launch Template version. Use a reviewed version, not an implicit latest version."
  type        = string
  default     = "$Default"
}

variable "subnet_ids" {
  description = "Private subnet IDs for the Auto Scaling Group."
  type        = list(string)
}

variable "blue_target_group_arn" {
  description = "ARN of the Blue application target group."
  type        = string
}

variable "green_target_group_arn" {
  description = "ARN of the Green application target group."
  type        = string
}

variable "health_check_target_group_arn" {
  description = "Dedicated target group used for ASG ELB health checks."
  type        = string
}

variable "min_size" {
  description = "Minimum ASG capacity. Defaults to zero for safe initialization."
  type        = number
  default     = 0
}

variable "desired_capacity" {
  description = "Desired ASG capacity. Defaults to zero for safe initialization."
  type        = number
  default     = 0
}

variable "max_size" {
  description = "Maximum ASG capacity. Defaults to zero for safe initialization."
  type        = number
  default     = 0
}

variable "health_check_grace_period" {
  description = "Seconds to wait before starting ASG health checks."
  type        = number
  default     = 300
}

variable "tags" {
  description = "Additional tags applied to the Auto Scaling Group."
  type        = map(string)
  default     = {}
}
