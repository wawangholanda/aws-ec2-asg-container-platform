output "lifecycle_hook_name" {
  description = "ASG termination lifecycle hook name."
  value       = aws_autoscaling_lifecycle_hook.termination_drain.name
}

output "lambda_function_arn" {
  description = "Lambda function that drains application targets before termination."
  value       = aws_lambda_function.termination_drain.arn
}

output "lambda_log_group_name" {
  description = "CloudWatch log group for the termination-drain Lambda."
  value       = aws_cloudwatch_log_group.termination_drain.name
}
