variable "name" {
  description = "Auto Scaling Group name."
  type        = string
}

variable "min_size" {
  description = "Minimum number of EC2 instances."
  type        = number
  default     = 1
}

variable "desired_capacity" {
  description = "Desired number of EC2 instances."
  type        = number
  default     = 1

  validation {
    condition     = var.desired_capacity >= var.min_size && var.desired_capacity <= var.max_size
    error_message = "desired_capacity must be between min_size and max_size."
  }
}

variable "max_size" {
  description = "Maximum number of EC2 instances."
  type        = number
  default     = 2
}

variable "subnet_ids" {
  description = "Private subnet IDs in which ASG instances can launch."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 1
    error_message = "Provide at least one subnet ID."
  }
}

variable "target_group_arns" {
  description = "Only the dedicated active-production Health Target Group ARN; application target groups are registered by the boot/deployment agents."
  type        = list(string)

  validation {
    condition     = length(var.target_group_arns) == 1
    error_message = "Attach exactly one dedicated Health Target Group to the ASG; application target groups must be managed separately."
  }
}

variable "launch_template_id" {
  description = "Launch Template ID."
  type        = string
}

variable "launch_template_version" {
  description = "Pinned numeric Launch Template version; CI/CD creates and selects later versions."
  type        = string
  default     = "1"
}

variable "health_check_type" {
  description = "ASG health source. Keep EC2 until first production bootstrap; ELB is safe only when the ASG is attached solely to the dedicated active-production Health Target Group."
  type        = string
  default     = "EC2"

  validation {
    condition     = contains(["EC2", "ELB"], var.health_check_type)
    error_message = "health_check_type must be EC2 or ELB."
  }
}

variable "health_check_grace_period" {
  description = "Grace period before ASG health checks can replace a new instance."
  type        = number
  default     = 600
}

variable "wait_for_capacity_timeout" {
  description = "How long Terraform waits for desired ASG capacity."
  type        = string
  default     = "10m"
}

variable "capacity_rebalance" {
  description = "Enable capacity rebalancing for Spot instances."
  type        = bool
  default     = false
}

variable "protect_from_scale_in" {
  description = "Protect instances from scale-in by default."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Tags propagated to instances launched by the ASG."
  type        = map(string)
  default     = {}
}
