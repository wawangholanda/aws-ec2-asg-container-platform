data "aws_iam_policy_document" "assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "this" {
  name               = var.role_name
  assume_role_policy = data.aws_iam_policy_document.assume_role.json
  tags               = var.tags
}

resource "aws_iam_role_policy_attachment" "ssm_managed_instance" {
  role       = aws_iam_role.this.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

locals {
  parameter_statements = length(var.ssm_parameter_arns) > 0 ? [
    {
      Sid      = "ReadRuntimeParameters"
      Effect   = "Allow"
      Action   = ["ssm:GetParameter", "ssm:GetParameters"]
      Resource = var.ssm_parameter_arns
    }
  ] : []

  target_group_statements = length(var.elbv2_target_group_arns) > 0 ? [
    {
      Sid      = "ManageApplicationTargetRegistration"
      Effect   = "Allow"
      Action   = ["elasticloadbalancing:RegisterTargets", "elasticloadbalancing:DeregisterTargets"]
      Resource = var.elbv2_target_group_arns
    },
    {
      Sid      = "ReadApplicationTargetHealth"
      Effect   = "Allow"
      Action   = ["elasticloadbalancing:DescribeTargetHealth"]
      Resource = var.elbv2_target_group_arns
    }
  ] : []

  kms_statements = length(var.kms_key_arns) > 0 ? [
    {
      Sid      = "DecryptRuntimeParameters"
      Effect   = "Allow"
      Action   = ["kms:Decrypt"]
      Resource = var.kms_key_arns
      Condition = {
        StringEquals = {
          "kms:ViaService" = "ssm.${var.aws_region}.amazonaws.com"
        }
        StringLike = {
          "kms:EncryptionContext:PARAMETER_ARN" = var.kms_parameter_arns
        }
      }
    }
  ] : []

  runtime_policy = {
    Version   = "2012-10-17"
    Statement = concat(local.parameter_statements, local.target_group_statements, local.kms_statements)
  }
}

resource "aws_iam_role_policy" "runtime_parameters" {
  count = length(var.ssm_parameter_arns) > 0 || length(var.kms_key_arns) > 0 ? 1 : 0

  name   = "${var.role_name}-runtime-parameters"
  role   = aws_iam_role.this.id
  policy = jsonencode(local.runtime_policy)

  lifecycle {
    precondition {
      condition     = length(var.kms_key_arns) == 0 || length(var.kms_parameter_arns) > 0
      error_message = "kms_parameter_arns must explicitly list the SecureString parameters that the EC2 role may decrypt."
    }
  }
}

resource "aws_iam_instance_profile" "this" {
  name = var.instance_profile_name
  role = aws_iam_role.this.name
  tags = var.tags
}
