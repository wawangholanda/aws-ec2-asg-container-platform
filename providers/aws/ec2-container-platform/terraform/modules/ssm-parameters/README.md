# SSM parameters module

Creates a set of SSM Parameter Store parameters from a map. SecureString is the default type.

**Security warning:** Terraform state contains parameter values. Use an encrypted remote state backend with strict access controls. Do not place real production secrets in a public example repository or an unprotected local state file.

## Outputs

- `parameter_arns`
- `parameter_names`
