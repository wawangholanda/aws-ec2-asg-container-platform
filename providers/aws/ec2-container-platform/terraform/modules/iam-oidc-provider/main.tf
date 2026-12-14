resource "aws_iam_openid_connect_provider" "this" {
  url            = var.provider_url
  client_id_list = var.client_id_list
  tags           = var.tags
}

output "arn" {
  description = "ARN of the IAM OIDC identity provider."
  value       = aws_iam_openid_connect_provider.this.arn
}

output "url" {
  description = "Issuer URL registered with IAM."
  value       = aws_iam_openid_connect_provider.this.url
}
