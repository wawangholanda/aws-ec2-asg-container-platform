variable "listener_arn" {
  description = "Listener ARN to which the rule is attached."
  type        = string
}

variable "priority" {
  description = "Unique listener-rule priority."
  type        = number

  validation {
    condition     = var.priority >= 1 && var.priority <= 50000
    error_message = "priority must be between 1 and 50000."
  }
}

variable "target_groups" {
  description = "Target group ARNs and forwarding weights. Weights should total 100 for predictable percentage splits."
  type = list(object({
    arn    = string
    weight = number
  }))

  validation {
    condition     = length(var.target_groups) >= 1 && length(var.target_groups) <= 5
    error_message = "Provide between one and five target groups."
  }

  validation {
    condition     = alltrue([for target in var.target_groups : target.weight >= 0 && target.weight <= 999])
    error_message = "Target group weights must be between 0 and 999."
  }

  validation {
    condition     = sum([for target in var.target_groups : target.weight]) > 0
    error_message = "At least one target group must have a non-zero forwarding weight."
  }
}

variable "host_header_values" {
  description = "Optional host-header values for this rule."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.host_header_values) > 0 || length(var.path_pattern_values) > 0
    error_message = "At least one host-header or path-pattern condition is required."
  }
}

variable "path_pattern_values" {
  description = "Optional path-pattern values for this rule."
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags applied to the listener rule."
  type        = map(string)
  default     = {}
}
