# IAM OIDC provider

Registers one externally hosted OIDC issuer in AWS IAM. This module does not expose GitLab, publish discovery metadata, or manage DNS/TLS/reverse-proxy infrastructure.

## Requirements

- `provider_url` is the exact HTTPS `iss` claim used in GitLab CI ID tokens.
- AWS must be able to retrieve `/.well-known/openid-configuration` and the advertised JWKS URL over the public internet.
- The discovery document's `issuer` must exactly match `provider_url`.
- `client_id_list` is restricted to exactly `sts.amazonaws.com`; additional audiences are rejected.

For a private/self-managed GitLab instance, follow the documented non-public-instance procedure. A public discovery endpoint whose document advertises a private `jwks_uri` is not sufficient. Keep the signing keys endpoint live so key rotations are reflected.

Create this provider once per issuer and reuse its ARN across role modules. Do not create duplicate IAM OIDC providers for each project or role.

No AWS resources are created by repository validation; this module is only a reusable definition.
