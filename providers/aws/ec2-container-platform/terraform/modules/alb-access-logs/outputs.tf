output "bucket_name" {
  description = "S3 bucket name for ALB access logs."
  value       = aws_s3_bucket.this.id
}

output "bucket_arn" {
  description = "S3 bucket ARN for ALB access-log policy."
  value       = aws_s3_bucket.this.arn
}
