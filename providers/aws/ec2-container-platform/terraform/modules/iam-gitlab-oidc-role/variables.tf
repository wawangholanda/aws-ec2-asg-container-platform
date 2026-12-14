variable "role_name" {
  description = "IAM role name for a GitLab CI workload."
  type        = string
}

variable "provider_url" {
  description = "Exact public issuer URL used by GitLab CI ID tokens."
  type        = string

  validation {
    condition     = can(regex("^https://[A-Za-z0-9.-]+(/[A-Za-z0-9._~/-]*)?$", var.provider_url)) && !endswith(var.provider_url, "/")
    error_message = "provider_url must be a canonical HTTPS issuer URL without a port, trailing slash, query, or fragment."
  }
}

variable "provider_arn" {
  description = "ARN of the separately managed IAM OIDC provider."
  type        = string

  validation {
    condition     = can(regex("^arn:aws:iam::[0-9]{12}:oidc-provider/.+$", var.provider_arn))
    error_message = "provider_arn must be an IAM OIDC provider ARN in the commercial AWS partition."
  }
}

variable "audience" {
  description = "Expected ID token audience."
  type        = string
  default     = "sts.amazonaws.com"

  validation {
    condition     = var.audience == "sts.amazonaws.com"
    error_message = "GitLab AWS federation must use sts.amazonaws.com as its audience."
  }
}

variable "allowed_subjects" {
  description = "Exact GitLab sub claim values, for example project_path:group/project:ref_type:branch:ref:main. Do not use wildcards."
  type        = list(string)

  validation {
    condition     = length(var.allowed_subjects) > 0 && alltrue([for subject in var.allowed_subjects : length(trimspace(subject)) > 0 && !strcontains(subject, "*") && !strcontains(subject, "?") && can(regex("^project_path:[^:]+:ref_type:(branch|tag):ref:.+$", subject))])
    error_message = "Provide exact GitLab project_path subject claims for a branch or tag; wildcard characters are prohibited."
  }
}

variable "max_session_duration" {
  description = "Maximum GitLab CI role session duration; fixed to one hour."
  type        = number
  default     = 3600

  validation {
    condition     = var.max_session_duration == 3600
    error_message = "GitLab CI federated roles are limited to a 3600-second session."
  }
}

variable "tags" {
  description = "Tags applied to the IAM role."
  type        = map(string)
  default     = {}
}
