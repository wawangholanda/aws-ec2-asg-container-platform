data "aws_caller_identity" "current" {}

locals {
  bucket_name = lower("${var.name}-${data.aws_caller_identity.current.account_id}-${replace(var.aws_region, "-", "")}-alb-logs")
}

#checkov:skip=CKV_AWS_18:Server access logging is configured through aws_s3_bucket_logging below; Checkov does not correlate the separate resource.
#checkov:skip=CKV_AWS_144:Cross-region replication is deferred until a DR destination and retention policy are approved; ALB log delivery remains in the same Region.
#checkov:skip=CKV_AWS_145:ALB access log delivery requires SSE-S3; AWS does not support SSE-KMS for this destination.
#checkov:skip=CKV2_AWS_62:No event-driven consumer is defined for access logs; the logs are retained for audit retrieval.
#tfsec:ignore:aws-s3-enable-bucket-logging The primary bucket has server access logging configured through aws_s3_bucket_logging to a separate audit bucket.
resource "aws_s3_bucket" "this" {
  #checkov:skip=CKV_AWS_21:Versioning is enabled by the separate aws_s3_bucket_versioning resource immediately below.
  #checkov:skip=CKV_AWS_144:Cross-region replication is deferred until a DR destination and retention policy are approved.
  #checkov:skip=CKV_AWS_145:ALB access log delivery requires SSE-S3; AWS does not support SSE-KMS for this destination.
  #checkov:skip=CKV2_AWS_62:No event-driven consumer is defined for access logs; the logs are retained for audit retrieval.
  bucket        = local.bucket_name
  force_destroy = false
  tags          = merge(var.tags, { Name = local.bucket_name })
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket                  = aws_s3_bucket.this.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

#tfsec:ignore:aws-s3-encryption-customer-key ALB access-log delivery requires SSE-S3; AWS does not support SSE-KMS for this destination.
resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  #checkov:skip=CKV_AWS_145:ALB access-log delivery requires SSE-S3; AWS does not support SSE-KMS for this destination.
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  #checkov:skip=CKV_AWS_300:ALB access logs are immutable delivered objects; multipart upload cleanup is not needed for this small log-only bucket.
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "expire-alb-access-logs"
    status = "Enabled"

    filter {
      prefix = ""
    }

    expiration {
      days = 365
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

locals {
  audit_bucket_name = lower("${var.name}-${data.aws_caller_identity.current.account_id}-${replace(var.aws_region, "-", "")}-audit")
}

# Terminal destination for this bucket's own server access logs. Do not enable
# logging on this destination; AWS warns that doing so creates recursive logs.
#checkov:skip=CKV_AWS_18:This is the terminal S3 server access log destination; AWS recommends not enabling logging on the destination to avoid recursion.
#checkov:skip=CKV_AWS_144:Cross-region replication is deferred until a DR destination and retention policy are approved.
#checkov:skip=CKV_AWS_145:S3 server access log destinations must use SSE-S3; AWS does not support SSE-KMS for delivered server access logs.
#checkov:skip=CKV2_AWS_62:No event-driven consumer is defined for the terminal audit log bucket.
#tfsec:ignore:aws-s3-enable-bucket-logging This is the terminal destination for the source bucket's server access logs; AWS recommends not enabling logging on the destination.
resource "aws_s3_bucket" "audit" {
  #checkov:skip=CKV_AWS_21:Versioning is enabled by the separate aws_s3_bucket_versioning resource immediately below.
  #checkov:skip=CKV_AWS_144:Cross-region replication is deferred until a DR destination and retention policy are approved.
  #checkov:skip=CKV_AWS_145:S3 server access log destinations must use SSE-S3; AWS does not support SSE-KMS for delivered server access logs.
  #checkov:skip=CKV2_AWS_62:No event-driven consumer is defined for the terminal audit log bucket.
  bucket        = local.audit_bucket_name
  force_destroy = false
  tags          = merge(var.tags, { Name = local.audit_bucket_name })
}

resource "aws_s3_bucket_public_access_block" "audit" {
  bucket                  = aws_s3_bucket.audit.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "audit" {
  bucket = aws_s3_bucket.audit.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

#tfsec:ignore:aws-s3-encryption-customer-key S3 server access log destinations must use SSE-S3; AWS does not support SSE-KMS for delivered server access logs.
resource "aws_s3_bucket_server_side_encryption_configuration" "audit" {
  #checkov:skip=CKV_AWS_145:S3 server access log destinations must use SSE-S3; AWS does not support SSE-KMS for delivered server access logs.
  bucket = aws_s3_bucket.audit.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "audit" {
  bucket = aws_s3_bucket.audit.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "audit" {
  #checkov:skip=CKV_AWS_300:This terminal audit log bucket receives only S3 server access logs; multipart upload cleanup is not needed for this log-only bucket.
  bucket = aws_s3_bucket.audit.id

  rule {
    id     = "expire-server-access-logs"
    status = "Enabled"

    filter {
      prefix = ""
    }

    expiration {
      days = 365
    }

    noncurrent_version_expiration {
      noncurrent_days = 30
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

data "aws_iam_policy_document" "audit_bucket" {
  statement {
    sid       = "AllowS3ServerAccessLogDelivery"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.audit.arn}/s3-server-access-logs/*"]

    principals {
      type        = "Service"
      identifiers = ["logging.s3.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [aws_s3_bucket.this.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_s3_bucket_policy" "audit" {
  bucket = aws_s3_bucket.audit.id
  policy = data.aws_iam_policy_document.audit_bucket.json
}

resource "aws_s3_bucket_logging" "this" {
  bucket        = aws_s3_bucket.this.id
  target_bucket = aws_s3_bucket.audit.id
  target_prefix = "s3-server-access-logs/"

  depends_on = [aws_s3_bucket_policy.audit]
}
