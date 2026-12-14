# EC2 IAM role module

Creates an EC2-trusted IAM role, attaches `AmazonSSMManagedInstanceCore`, creates an instance profile, and optionally grants read/decrypt access to explicitly supplied SSM parameters and customer-managed KMS keys, plus register/deregister and health-inspection permissions for explicitly supplied application target groups.

When `kms_key_arns` is empty, the module does not add a customer-managed KMS decrypt statement. The AWS-managed SSM key is handled by the service.

When customer-managed keys are supplied, also pass `kms_parameter_arns` with the exact SecureString parameter ARNs. The generated `kms:Decrypt` statement requires both the regional SSM `kms:ViaService` condition and an exact `kms:EncryptionContext:PARAMETER_ARN` match. Wildcard parameter ARNs are rejected, and Terraform blocks a KMS-enabled role when the allowlist is empty.

## Outputs

- `role_name`
- `role_arn`
- `instance_profile_name`
- `instance_profile_arn`
