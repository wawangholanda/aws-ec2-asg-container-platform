# ALB access logs module

Creates a dedicated S3 bucket for public and internal Application Load Balancer access logs.

Security controls:
- S3 Block Public Access enabled.
- Bucket owner enforced object ownership; ACLs disabled.
- Server-side encryption with SSE-S3 (required for ALB log delivery).
- Versioning enabled.
- Access-log objects expire after 365 days; noncurrent versions expire after 30 days.
- The calling composition root must attach a bucket policy for the ELB log-delivery service principal, scoped to its account, region, and public/internal prefixes.

The bucket name is deterministic and scoped by platform name, AWS account ID, and Region. The bucket is not force-destroyed.
