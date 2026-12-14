output "parameter_names" {
  description = "SSM parameter names for ASG identity, Launch Template, and capacity metadata."
  value = merge(
    {
      for key, parameter in aws_ssm_parameter.terraform_managed :
      key => parameter.name
    },
    {
      for key, parameter in aws_ssm_parameter.ci_managed :
      key => parameter.name
    }
  )
}
