output "name" {
  description = "Auto Scaling Group name."
  value       = aws_autoscaling_group.this.name
}

output "arn" {
  description = "Auto Scaling Group ARN."
  value       = aws_autoscaling_group.this.arn
}

output "min_size" {
  description = "Configured minimum capacity."
  value       = aws_autoscaling_group.this.min_size
}

output "desired_capacity" {
  description = "Configured desired capacity."
  value       = aws_autoscaling_group.this.desired_capacity
}

output "max_size" {
  description = "Configured maximum capacity."
  value       = aws_autoscaling_group.this.max_size
}
