variable "name" {
  description = "Short platform resource prefix."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9-]{1,40}$", var.name))
    error_message = "name must contain 1-40 letters, numbers, or hyphens."
  }
}

variable "asg_name" {
  description = "Auto Scaling Group name."
  type        = string
}

variable "asg_arn" {
  description = "Auto Scaling Group ARN used to scope lifecycle permissions."
  type        = string
}

variable "target_group_arns" {
  description = "The four Public/Internal Blue/Green application target group ARNs. The dedicated ASG Health Target Group is intentionally excluded."
  type        = list(string)

  validation {
    condition     = length(var.target_group_arns) == 4 && length(distinct(var.target_group_arns)) == 4
    error_message = "Exactly four distinct application target group ARNs are required."
  }
}

variable "heartbeat_timeout_seconds" {
  description = "Maximum lifecycle wait between heartbeats."
  type        = number
  default     = 7200

  validation {
    condition     = var.heartbeat_timeout_seconds >= 30 && var.heartbeat_timeout_seconds <= 7200
    error_message = "heartbeat_timeout_seconds must be between 30 and 7200."
  }
}

variable "drain_timeout_seconds" {
  description = "Maximum time one Lambda invocation waits for all application target groups to drain."
  type        = number
  default     = 720

  validation {
    condition     = var.drain_timeout_seconds >= 1 && var.drain_timeout_seconds <= 780
    error_message = "drain_timeout_seconds must be between 1 and 780."
  }
}

variable "lambda_timeout_seconds" {
  description = "Lambda timeout; must exceed the drain timeout and remain within the AWS Lambda maximum."
  type        = number
  default     = 840

  validation {
    condition     = var.lambda_timeout_seconds > var.drain_timeout_seconds + 30 && var.lambda_timeout_seconds <= 900
    error_message = "lambda_timeout_seconds must be between 60 and 900."
  }
}

variable "poll_interval_seconds" {
  description = "Polling interval while waiting for target deregistration."
  type        = number
  default     = 10

  validation {
    condition     = var.poll_interval_seconds >= 1 && var.poll_interval_seconds <= 60
    error_message = "poll_interval_seconds must be between 1 and 60."
  }
}

variable "heartbeat_interval_seconds" {
  description = "Interval for extending the ASG lifecycle wait."
  type        = number
  default     = 60

  validation {
    condition     = var.heartbeat_interval_seconds >= 1 && var.heartbeat_interval_seconds < var.heartbeat_timeout_seconds
    error_message = "heartbeat_interval_seconds must be positive and lower than the lifecycle heartbeat timeout."
  }
}

variable "lambda_kms_key_arn" {
  description = "Customer-managed KMS key ARN for Lambda environment variables and the encrypted dead-letter queue."
  type        = string
}

variable "cloudwatch_log_kms_key_arn" {
  description = "Customer-managed KMS key ARN for the Lambda CloudWatch log group."
  type        = string
}

variable "reserved_concurrent_executions" {
  description = "Maximum concurrent termination-drain invocations reserved for this function."
  type        = number
  default     = 10

  validation {
    condition     = var.reserved_concurrent_executions >= 1 && var.reserved_concurrent_executions <= 1000
    error_message = "reserved_concurrent_executions must be between 1 and 1000."
  }
}

variable "tags" {
  description = "Tags applied to the Lambda function and log group."
  type        = map(string)
  default     = {}
}
