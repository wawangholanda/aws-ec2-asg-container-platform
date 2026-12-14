#checkov:skip=CKV2_AWS_34:Module validation requires a customer-managed KMS key for SecureString; String and StringList are explicitly non-secret configuration.
resource "aws_ssm_parameter" "this" {
  #checkov:skip=CKV2_AWS_34:Module validation requires a customer-managed KMS key for SecureString; String and StringList are explicitly non-secret configuration.
  #checkov:skip=CKV_AWS_337:SecureString parameters are required by module validation to specify an explicit customer-managed KMS key_id; String and StringList values are non-secret configuration.
  for_each = nonsensitive(toset(keys(var.parameters)))

  name        = each.key
  description = var.parameters[each.key].description
  type        = var.parameters[each.key].type
  value       = var.parameters[each.key].value
  key_id      = var.parameters[each.key].key_id
  overwrite   = false

  tags = var.tags
}
