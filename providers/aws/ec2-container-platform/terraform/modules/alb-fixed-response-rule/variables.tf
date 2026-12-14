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

variable "host_header_values" {
  description = "Host-header values matched by this rule."
  type        = list(string)
  default     = []

  validation {
    condition     = length(var.host_header_values) > 0 || length(var.path_pattern_values) > 0
    error_message = "At least one host-header or path-pattern condition is required."
  }
}

variable "path_pattern_values" {
  description = "Optional path-pattern values matched by this rule."
  type        = list(string)
  default     = []
}

variable "content_type" {
  description = "Fixed response content type."
  type        = string
  default     = "text/plain"
}

variable "message_body" {
  description = "Fixed response message."
  type        = string
  default     = "Temporarily unavailable"
}

variable "status_code" {
  description = "HTTP status code returned by the fixed response."
  type        = number
  default     = 503

  validation {
    condition     = contains([200, 202, 204, 400, 401, 403, 404, 405, 408, 429, 500, 502, 503, 504], var.status_code)
    error_message = "status_code must be a supported ALB fixed-response status code."
  }
}

variable "tags" {
  description = "Tags applied to the listener rule."
  type        = map(string)
  default     = {}
}
