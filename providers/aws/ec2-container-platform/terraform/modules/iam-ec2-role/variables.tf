variable "role_name" {
  description = "IAM role name for EC2."
  type        = string
}

variable "instance_profile_name" {
  description = "Instance profile name attached to the launch template."
  type        = string
}

variable "aws_region" {
  description = "AWS region used to constrain KMS decryption through SSM."
  type        = string
}

variable "ssm_parameter_arns" {
  description = "SSM parameter ARNs the EC2 role may read."
  type        = list(string)
  default     = []
}

variable "elbv2_target_group_arns" {
  description = "Application target groups the EC2 role may register and deregister during boot and shutdown."
  type        = list(string)
  default     = []
}

variable "kms_key_arns" {
  description = "Customer-managed KMS key ARNs used by SecureString parameters. Leave empty for the AWS-managed SSM key."
  type        = list(string)
  default     = []
}

variable "kms_parameter_arns" {
  description = "Exact SSM SecureString parameter ARNs permitted in the KMS encryption context."
  type        = list(string)
  default     = []

  validation {
    condition = alltrue([
      for arn in var.kms_parameter_arns :
      can(regex("^arn:aws:ssm:[a-z0-9-]+:[0-9]{12}:parameter/[^*?]+$", arn))
    ])
    error_message = "kms_parameter_arns must contain exact SSM parameter ARNs without wildcards."
  }
}

variable "tags" {
  description = "Tags applied to the IAM role and instance profile."
  type        = map(string)
  default     = {}
}
