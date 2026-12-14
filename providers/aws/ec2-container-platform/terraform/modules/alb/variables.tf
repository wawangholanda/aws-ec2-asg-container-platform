variable "name" {
  description = "ALB name. AWS limits this value to 32 characters."
  type        = string

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 32
    error_message = "ALB name must be between 1 and 32 characters."
  }
}

variable "internal" {
  description = "Whether the ALB is internal."
  type        = bool
}

variable "subnet_ids" {
  description = "At least two subnets in different Availability Zones."
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 2
    error_message = "An Application Load Balancer requires at least two subnets."
  }
}

variable "security_group_ids" {
  description = "Security groups attached to the ALB."
  type        = list(string)
}

variable "listener_port" {
  description = "HTTP listener port. HTTP redirects to HTTPS when certificate_arn is set."
  type        = number
  default     = 80
}

variable "https_listener_port" {
  description = "HTTPS listener port."
  type        = number
  default     = 443
}

variable "certificate_arn" {
  description = "Optional ACM certificate ARN in the same AWS region as the ALB. When set, HTTPS is created and HTTP redirects to it."
  type        = string
  default     = null
  nullable    = true
}

variable "ssl_policy" {
  description = "ELB security policy for the HTTPS listener."
  type        = string
  default     = "ELBSecurityPolicy-TLS13-1-2-2021-06"
}

variable "idle_timeout" {
  description = "ALB idle timeout in seconds."
  type        = number
  default     = 60
}

variable "enable_deletion_protection" {
  description = "Enable ALB deletion protection."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to the ALB and listener."
  type        = map(string)
  default     = {}
}

variable "access_logs_bucket" {
  description = "S3 bucket name for ALB access logs; bucket policy must allow the ELB log-delivery service."
  type        = string
}

variable "access_logs_prefix" {
  description = "Separate object prefix for this ALB, such as public or internal."
  type        = string
}

variable "waf_web_acl_arn" {
  description = "Optional regional WAFv2 Web ACL ARN. Supply an existing Web ACL for the public ALB; internal ALBs may omit it."
  type        = string
  default     = null
}
