locals {
  issuer_hostpath = trimprefix(var.provider_url, "https://")

  assume_role_policy = {
    Version = "2012-10-17"
    Statement = [{
      Sid    = "GitLabCiWebIdentity"
      Effect = "Allow"
      Principal = {
        Federated = var.provider_arn
      }
      Action = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.issuer_hostpath}:aud" = var.audience
          "${local.issuer_hostpath}:sub" = var.allowed_subjects
        }
      }
    }]
  }
}

resource "aws_iam_role" "this" {
  name                 = var.role_name
  assume_role_policy   = jsonencode(local.assume_role_policy)
  max_session_duration = var.max_session_duration
  tags                 = var.tags

  lifecycle {
    precondition {
      condition     = endswith(var.provider_arn, "oidc-provider/${local.issuer_hostpath}")
      error_message = "provider_arn must identify the IAM OIDC provider registered for provider_url."
    }
  }
}

output "role_arn" {
  description = "ARN of the GitLab CI federated role."
  value       = aws_iam_role.this.arn
}

output "role_name" {
  description = "Name of the GitLab CI federated role."
  value       = aws_iam_role.this.name
}
