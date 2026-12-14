data "aws_caller_identity" "current" {}

data "archive_file" "termination_drain" {
  type        = "zip"
  source_dir  = "${path.module}/lambda"
  output_path = "${path.root}/.terraform/${var.name}-asg-termination-drain.zip"
}

locals {
  function_name                       = "${var.name}-asg-termination-drain"
  log_group_name                      = "/aws/lambda/${local.function_name}"
  autoscaling_service_linked_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling"
}

resource "aws_cloudwatch_log_group" "termination_drain" {
  name              = local.log_group_name
  retention_in_days = 365
  kms_key_id        = var.cloudwatch_log_kms_key_arn
  tags              = var.tags
}

resource "aws_sqs_queue" "termination_drain_dlq" {
  name                      = "${local.function_name}-dlq"
  message_retention_seconds = 1209600
  kms_master_key_id         = var.lambda_kms_key_arn
  tags                      = var.tags
}

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "termination_drain" {
  name               = local.function_name
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  tags               = var.tags
}

#tfsec:ignore:aws-iam-no-policy-wildcards The only wildcard is the read-only DescribeAutoScalingInstances API, which requires Resource "*".
data "aws_iam_policy_document" "termination_drain" {
  statement {
    sid       = "CompleteAndHeartbeatLifecycleAction"
    effect    = "Allow"
    actions   = ["autoscaling:CompleteLifecycleAction", "autoscaling:RecordLifecycleActionHeartbeat"]
    resources = [var.asg_arn]
  }

  #tfsec:ignore:aws-iam-no-policy-wildcards DescribeAutoScalingInstances is a read-only Describe API that requires Resource "*".
  statement {
    sid       = "CheckLifecycleIdempotency"
    effect    = "Allow"
    actions   = ["autoscaling:DescribeAutoScalingInstances"]
    resources = ["*"]
  }

  statement {
    sid       = "DrainApplicationTargetGroups"
    effect    = "Allow"
    actions   = ["elasticloadbalancing:DeregisterTargets", "elasticloadbalancing:DescribeTargetHealth"]
    resources = var.target_group_arns
  }

  statement {
    sid       = "WriteLambdaLogs"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.termination_drain.arn}:*"]
  }

  statement {
    sid       = "SendFailedInvocationsToDLQ"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.termination_drain_dlq.arn]
  }

  statement {
    sid       = "UseCustomerManagedLambdaKey"
    effect    = "Allow"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = [var.lambda_kms_key_arn]
  }
}

resource "aws_iam_role_policy" "termination_drain" {
  name   = "${local.function_name}-runtime"
  role   = aws_iam_role.termination_drain.id
  policy = data.aws_iam_policy_document.termination_drain.json
}

resource "aws_lambda_function" "termination_drain" {
  #checkov:skip=CKV_AWS_117:This function calls AWS public control-plane APIs only and has no private VPC resource dependency; VPC attachment is not required for its operation.
  #checkov:skip=CKV_AWS_272:No Lambda signing profile or signed-artifact pipeline exists yet. Production activation remains blocked until signed deployment artifacts and a code-signing configuration are introduced.
  function_name                  = local.function_name
  description                    = "Deregisters and drains an EC2 instance from all four application target groups before ASG termination."
  role                           = aws_iam_role.termination_drain.arn
  runtime                        = "python3.12"
  handler                        = "handler.lambda_handler"
  filename                       = data.archive_file.termination_drain.output_path
  source_code_hash               = data.archive_file.termination_drain.output_base64sha256
  timeout                        = var.lambda_timeout_seconds
  memory_size                    = 256
  reserved_concurrent_executions = var.reserved_concurrent_executions
  kms_key_arn                    = var.lambda_kms_key_arn

  tracing_config {
    mode = "Active"
  }

  dead_letter_config {
    target_arn = aws_sqs_queue.termination_drain_dlq.arn
  }

  environment {
    variables = {
      TARGET_GROUP_ARNS          = jsonencode(var.target_group_arns)
      DRAIN_TIMEOUT_SECONDS      = tostring(var.drain_timeout_seconds)
      POLL_INTERVAL_SECONDS      = tostring(var.poll_interval_seconds)
      HEARTBEAT_INTERVAL_SECONDS = tostring(var.heartbeat_interval_seconds)
    }
  }

  tags = var.tags

  depends_on = [
    aws_cloudwatch_log_group.termination_drain,
    aws_iam_role_policy.termination_drain,
    aws_sqs_queue.termination_drain_dlq
  ]
}

resource "aws_lambda_permission" "autoscaling_invoke" {
  statement_id  = "AllowAutoScalingLifecycleInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.termination_drain.function_name
  principal     = local.autoscaling_service_linked_role_arn
}

resource "aws_autoscaling_lifecycle_hook" "termination_drain" {
  name                    = "${var.name}-termination-drain"
  autoscaling_group_name  = var.asg_name
  lifecycle_transition    = "autoscaling:EC2_INSTANCE_TERMINATING"
  heartbeat_timeout       = var.heartbeat_timeout_seconds
  default_result          = "CONTINUE"
  notification_target_arn = aws_lambda_function.termination_drain.arn

  depends_on = [aws_lambda_permission.autoscaling_invoke]
}
