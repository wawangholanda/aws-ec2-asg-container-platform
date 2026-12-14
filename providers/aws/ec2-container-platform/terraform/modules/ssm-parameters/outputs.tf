output "parameter_arns" {
  description = "Map of parameter names to their ARNs."
  value       = { for name, parameter in aws_ssm_parameter.this : name => parameter.arn }
}

output "parameter_names" {
  description = "Map of parameter names to their actual names."
  value       = { for name, parameter in aws_ssm_parameter.this : name => parameter.name }
}
