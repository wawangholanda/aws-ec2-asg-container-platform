variable "name" {
  description = "Short platform name used in the globally unique, account/region-scoped bucket name."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{1,21}$", var.name))
    error_message = "name must be 1-21 lowercase letters, numbers, or hyphens so generated S3 bucket names remain within the 63-character limit."
  }
}

variable "aws_region" {
  description = "AWS Region containing the ALBs and access-log bucket."
  type        = string
}

variable "tags" {
  description = "Tags applied to the access-log bucket."
  type        = map(string)
  default     = {}
}
