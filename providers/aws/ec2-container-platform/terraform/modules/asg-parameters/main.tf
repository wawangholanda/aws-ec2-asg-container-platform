locals {
  terraform_managed = {
    auto_scaling_group_name = {
      path        = "identity/auto_scaling_group_name"
      description = "Auto Scaling Group name managed by Terraform."
      value       = var.auto_scaling_group_name
    }
    launch_template_id = {
      path        = "identity/launch_template_id"
      description = "Launch Template ID managed by Terraform."
      value       = var.launch_template_id
    }
    min_size = {
      path        = "capacity/min_size"
      description = "ASG minimum capacity managed by Terraform."
      value       = var.min_size
    }
    max_size = {
      path        = "capacity/max_size"
      description = "ASG maximum capacity managed by Terraform."
      value       = var.max_size
    }
  }

  ci_managed = {
    launch_template_version = {
      path        = "launch_template/version"
      description = "Active Launch Template version; updated by CI/CD."
      value       = var.launch_template_version
    }
    ami_id = {
      path        = "launch_template/ami_id"
      description = "AMI in the active Launch Template; updated by CI/CD."
      value       = var.ami_id
    }
    instance_type = {
      path        = "launch_template/instance_type"
      description = "Active EC2 instance type; updated by CI/CD."
      value       = var.instance_type
    }
    desired_capacity = {
      path        = "capacity/desired_capacity"
      description = "ASG desired capacity; updated by CI/CD."
      value       = var.desired_capacity
    }
  }
}

#checkov:skip=CKV2_AWS_34:These are non-secret operational identifiers and capacity values stored as SSM String parameters; application secrets use SecureString.
resource "aws_ssm_parameter" "terraform_managed" {
  #checkov:skip=CKV2_AWS_34:These are non-secret operational identifiers and capacity values stored as SSM String parameters; application secrets use SecureString.
  for_each = local.terraform_managed

  name        = "${var.parameter_path_prefix}/asg/${each.value.path}"
  description = each.value.description
  type        = "String"
  value       = each.value.value
  overwrite   = false
  tags        = var.tags
}

#checkov:skip=CKV2_AWS_34:These are non-secret AMI, instance type and capacity pointers stored as SSM String parameters; application secrets use SecureString.
resource "aws_ssm_parameter" "ci_managed" {
  #checkov:skip=CKV2_AWS_34:These are non-secret AMI, instance type and capacity pointers stored as SSM String parameters; application secrets use SecureString.
  for_each = local.ci_managed

  name        = "${var.parameter_path_prefix}/asg/${each.value.path}"
  description = each.value.description
  type        = "String"
  value       = each.value.value
  overwrite   = false
  tags        = var.tags

  # CI/CD owns these values after the initial Terraform bootstrap.
  lifecycle {
    ignore_changes = [value]
  }
}
