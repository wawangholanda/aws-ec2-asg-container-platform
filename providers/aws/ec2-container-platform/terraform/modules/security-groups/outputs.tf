output "public_alb_security_group_id" {
  description = "Security group ID for the public ALB."
  value       = aws_security_group.public_alb.id
}

output "internal_alb_security_group_id" {
  description = "Security group ID for the internal ALB."
  value       = aws_security_group.internal_alb.id
}

output "instance_security_group_id" {
  description = "Security group ID for application EC2 instances."
  value       = aws_security_group.instances.id
}
