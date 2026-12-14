variable "provider_url" {
  description = "Public HTTPS OIDC issuer URL. Its discovery document and JWKS must be reachable by AWS."
  type        = string

  validation {
    condition     = can(regex("^https://[A-Za-z0-9.-]+(/[A-Za-z0-9._~/-]*)?$", var.provider_url)) && !endswith(var.provider_url, "/")
    error_message = "provider_url must be a canonical HTTPS issuer URL without a port, trailing slash, query, or fragment."
  }
}

variable "client_id_list" {
  description = "The sole allowed OIDC audience for GitLab-to-AWS federation."
  type        = list(string)
  default     = ["sts.amazonaws.com"]

  validation {
    condition     = length(var.client_id_list) == 1 && var.client_id_list[0] == "sts.amazonaws.com"
    error_message = "GitLab AWS federation must allow only the sts.amazonaws.com audience."
  }
}

variable "tags" {
  description = "Tags applied to the IAM identity provider."
  type        = map(string)
  default     = {}
}
