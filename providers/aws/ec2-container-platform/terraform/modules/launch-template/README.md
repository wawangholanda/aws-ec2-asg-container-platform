# Launch Template module

Creates an EC2 Launch Template with:

- Configurable AMI and instance type
- EC2 instance profile and security groups
- IMDSv2 required
- Configurable IMDS hop limit (default 2 for container access to instance-profile credentials)
- Encrypted gp3 root EBS volume
- Instance and volume tag specifications

The module accepts raw user data and base64-encodes it for the AWS provider.

## Outputs

- `id`
- `latest_version`
- `name`
