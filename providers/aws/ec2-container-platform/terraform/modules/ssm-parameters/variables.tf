variable "parameters" {
  description = "Map of parameter name to its description, type, value, and optional KMS key ID."
  sensitive   = true
  type = map(object({
    description = string
    value       = string
    type        = optional(string, "SecureString")
    key_id      = optional(string)
  }))

  validation {
    condition     = alltrue([for name in keys(nonsensitive(var.parameters)) : startswith(name, "/") && length(name) <= 1011])
    error_message = "SSM parameter names must start with / and be no longer than 1011 characters."
  }

  validation {
    condition     = alltrue([for parameter in values(nonsensitive(var.parameters)) : contains(["String", "StringList", "SecureString"], parameter.type)])
    error_message = "Parameter type must be String, StringList, or SecureString."
  }

  validation {
    condition = alltrue([
      for parameter in values(nonsensitive(var.parameters)) :
      parameter.type != "SecureString" || try(length(trimspace(parameter.key_id)) > 0, false)
    ])
    error_message = "Every SecureString parameter must specify an explicit customer-managed KMS key_id."
  }
}

variable "tags" {
  description = "Tags applied to all parameters."
  type        = map(string)
  default     = {}
}
