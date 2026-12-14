output "arn" {
  description = "Target group ARN."
  value       = aws_lb_target_group.this.arn
}

output "arn_suffix" {
  description = "Target group ARN suffix."
  value       = aws_lb_target_group.this.arn_suffix
}

output "name" {
  description = "Target group name."
  value       = aws_lb_target_group.this.name
}
