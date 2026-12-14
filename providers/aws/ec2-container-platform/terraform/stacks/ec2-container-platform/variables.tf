variable "public_alb_certificate_arn" {
  description = "Required ACM certificate ARN for the public ALB HTTPS listener."
  type        = string
  validation {
    condition     = startswith(var.public_alb_certificate_arn, "arn:aws:acm:${var.aws_region}:")
    error_message = "A valid public ACM certificate ARN is required for the production stack."
  }
}

variable "internal_alb_certificate_arn" {
  description = "Required ACM certificate ARN for the internal ALB HTTPS listener."
  type        = string
  validation {
    condition     = startswith(var.internal_alb_certificate_arn, "arn:aws:acm:${var.aws_region}:")
    error_message = "A valid internal ACM certificate ARN is required for the production stack."
  }
}

variable "aws_region" {
  type    = string
  default = "ap-southeast-3"
}
variable "name" {
  type = string
  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 21 && can(regex("^[a-zA-Z0-9-]+$", var.name))
    error_message = "name must use only letters, numbers, and hyphens and be 1-21 characters so ALB and target-group names stay within AWS limits."
  }
}
variable "service_name" {
  description = "Exact consumer repository slug used in the shared SSM namespace."
  type        = string
  validation {
    condition     = can(regex("^[a-zA-Z0-9_.-]+$", var.service_name))
    error_message = "service_name must be the repository slug and may contain only letters, numbers, dots, underscores, and hyphens."
  }
}
variable "image_repository" {
  description = "Exact Harbor registry/project/repository path allowed for this service's immutable deployment images; no scheme or tag."
  type        = string
  validation {
    condition     = can(regex("^[A-Za-z0-9.-]+(:[0-9]{1,5})?/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$", var.image_repository))
    error_message = "image_repository must be registry[:port]/project/repository with no scheme, tag, or digest."
  }
}
variable "vpc_id" {
  type        = string
  description = "Existing VPC ID. This example will not manage the VPC."
}
variable "public_subnet_ids" {
  type        = list(string)
  description = "At least two existing public subnet IDs in different AZs."
}
variable "private_subnet_ids" {
  type        = list(string)
  description = "Existing private subnet IDs used by the ASG."
}
variable "public_ingress_cidrs" {
  type = list(string)
}
variable "internal_ingress_cidrs" {
  type        = list(string)
  description = "Approved client CIDRs, commonly the existing VPC CIDR."
}
variable "blue_port" {
  type    = number
  default = 6060
  validation {
    condition     = var.blue_port >= 1 && var.blue_port <= 65535
    error_message = "blue_port must be a valid TCP port."
  }
}
variable "green_port" {
  type    = number
  default = 6061
  validation {
    condition     = var.green_port >= 1 && var.green_port <= 65535 && var.green_port != var.blue_port
    error_message = "green_port must be a valid TCP port and must differ from blue_port."
  }
}
variable "health_check_path" {
  type    = string
  default = "/healthz"
  validation {
    condition     = startswith(var.health_check_path, "/")
    error_message = "health_check_path must start with /."
  }
}

variable "container_port" {
  description = "Application listening port inside the container. The example applications listen on 8080; Blue/Green host ports are configured separately."
  type        = number
  default     = 8080
  validation {
    condition     = var.container_port >= 1 && var.container_port <= 65535
    error_message = "container_port must be a valid TCP port."
  }
}
variable "health_agent_path" {
  description = "Dedicated ALB/health-agent readiness endpoint path."
  type        = string
  default     = "/health/ready"
  validation {
    condition     = startswith(var.health_agent_path, "/")
    error_message = "health_agent_path must start with /."
  }
}
variable "health_agent_port" {
  description = "Dedicated active-slot readiness agent port."
  type        = number
  default     = 9000
  validation {
    condition     = var.health_agent_port >= 1 && var.health_agent_port <= 65535 && !contains([var.blue_port, var.green_port], var.health_agent_port)
    error_message = "health_agent_port must be a valid TCP port distinct from the application host ports."
  }
}
variable "ami_id" {
  type        = string
  description = "ARM64 AMI ID compatible with the selected Graviton instance type."
}
variable "instance_type" {
  description = "Initial EC2 instance type; defaults to a small Graviton instance."
  type        = string
  default     = "t4g.small"
}
variable "root_volume_size" {
  type    = number
  default = 12
}
variable "asg_min_size" {
  description = "Minimum ASG capacity managed by Terraform."
  type        = number
  default     = 1
}
variable "asg_desired_capacity" {
  description = "Initial desired capacity; CI/CD owns it after bootstrap."
  type        = number
  default     = 1
}
variable "asg_max_size" {
  description = "Maximum ASG capacity managed by Terraform."
  type        = number
  default     = 2
}
variable "kms_key_arns" {
  description = "Optional customer-managed KMS key ARNs for manually-created SecureString environment parameters."
  type        = list(string)
  default     = []
}
variable "user_data" {
  type    = string
  default = ""
}
variable "tags" {
  type    = map(string)
  default = {}
}

variable "public_staging_host_header" {
  description = "Approved host header used by the public ALB staging listener rule."
  type        = string
}

variable "internal_staging_host_header" {
  description = "Approved host header used by the internal ALB staging listener rule."
  type        = string
}

variable "lambda_kms_key_arn" {
  description = "Customer-managed KMS key ARN for Lambda environment variables and its encrypted dead-letter queue."
  type        = string
}

variable "cloudwatch_log_kms_key_arn" {
  description = "Customer-managed KMS key ARN for the termination-drain CloudWatch log group."
  type        = string
}

variable "public_alb_waf_web_acl_arn" {
  description = "ARN of an existing regional WAFv2 Web ACL to associate with the public ALB. Required before deployment."
  type        = string
}
