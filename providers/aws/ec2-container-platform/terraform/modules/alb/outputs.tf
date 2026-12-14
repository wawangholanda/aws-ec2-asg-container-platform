output "arn" {
  description = "ALB ARN."
  value       = aws_lb.this.arn
}

output "dns_name" {
  description = "ALB DNS name."
  value       = aws_lb.this.dns_name
}

output "zone_id" {
  description = "ALB Route 53 hosted zone ID."
  value       = aws_lb.this.zone_id
}

output "listener_arn" {
  description = "HTTPS listener ARN when ACM is configured, otherwise the HTTP listener ARN."
  value       = var.certificate_arn == null ? aws_lb_listener.http.arn : aws_lb_listener.https[0].arn
}

output "http_listener_arn" {
  description = "HTTP listener ARN, used for redirects when HTTPS is enabled."
  value       = aws_lb_listener.http.arn
}

output "https_listener_arn" {
  description = "HTTPS listener ARN, null when no ACM certificate is configured."
  value       = try(aws_lb_listener.https[0].arn, null)
}

output "security_group_ids" {
  description = "Security groups attached to the ALB."
  value       = aws_lb.this.security_groups
}
