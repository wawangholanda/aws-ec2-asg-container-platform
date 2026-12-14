variable "name" {
  description = "Target group name. AWS limits this value to 32 characters."
  type        = string

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 32
    error_message = "Target group name must be between 1 and 32 characters."
  }
}

variable "vpc_id" {
  description = "VPC ID for the target group."
  type        = string
}

variable "port" {
  description = "Destination port for registered targets."
  type        = number
}

variable "protocol" {
  description = "Target group protocol."
  type        = string
  default     = "HTTP"
}

variable "target_type" {
  description = "Target type, typically instance for EC2 Auto Scaling."
  type        = string
  default     = "instance"
}

variable "health_check_path" {
  description = "HTTP health-check path."
  type        = string
  default     = "/healthz"
}

variable "health_check_protocol" {
  description = "Health-check protocol."
  type        = string
  default     = "HTTP"
}

variable "health_check_matcher" {
  description = "Accepted HTTP status codes."
  type        = string
  default     = "200-399"
}

variable "health_check_interval" {
  description = "Health-check interval in seconds."
  type        = number
  default     = 30
}

variable "health_check_timeout" {
  description = "Health-check timeout in seconds."
  type        = number
  default     = 5
}

variable "healthy_threshold" {
  description = "Consecutive successful checks required."
  type        = number
  default     = 2
}

variable "unhealthy_threshold" {
  description = "Consecutive failed checks required."
  type        = number
  default     = 3
}

variable "deregistration_delay" {
  description = "Target deregistration delay in seconds."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags applied to the target group."
  type        = map(string)
  default     = {}
}
