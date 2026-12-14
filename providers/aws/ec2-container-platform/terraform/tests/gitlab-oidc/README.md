# GitLab OIDC Terraform validation fixture

This root instantiates the reusable OIDC provider and GitLab federated-role modules with reserved example values. CI runs Terraform init with backend disabled and Terraform validate only. It does not create AWS resources or contact AWS APIs.

Replace no example issuer, project path, account identifier, or ARN here with production values. Real issuer and subject claims are deployment-time inputs after the public discovery/JWKS endpoint is verified.
