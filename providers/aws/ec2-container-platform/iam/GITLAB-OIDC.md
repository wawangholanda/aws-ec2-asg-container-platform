# GitLab CI to AWS federation

## Chosen authentication model

GitLab CI jobs request short-lived ID tokens and exchange them with AWS STS using `AssumeRoleWithWebIdentity`. No long-lived AWS access key is stored in GitLab CI variables.

## Self-managed GitLab network requirement

The GitLab web application can remain private, but AWS must be able to fetch the issuer's OIDC discovery document and JWKS over public HTTPS. The public issuer URL must exactly match the ID token `iss` claim, and the discovery document's `issuer` must match it too. The advertised `jwks_uri` must also be publicly reachable.

For a private self-managed GitLab instance, the supported workaround is to host both the OIDC discovery document and JWKS at a public HTTPS location (for example, a dedicated S3 bucket). Configure GitLab's custom ID-token issuer setting, `gitlab_rails['ci_id_tokens_issuer_url']`, to that public issuer URL. This changes the token's `iss` claim only; it does not rewrite the discovery document served by the private GitLab instance. Therefore, publish a discovery JSON whose `issuer` exactly equals the public issuer URL and whose `jwks_uri` points to the public JWKS object. Keep the JWKS synchronized with GitLab's current signing keys, including key rotation.

Do not simply proxy the private discovery document if it advertises the private GitLab hostname in `issuer` or `jwks_uri`. In GitLab 19.3.6, 19.4.3, 19.5.1 and later, the discovery document can return a `jwks_uri` built from the instance URL; the static public discovery document is therefore especially important for this workaround.

For an S3 hosting design, block public ACLs, grant anonymous `s3:GetObject` only to the two exact OIDC objects, do not grant public `ListBucket` or write access, and restrict `PutObject` to a tightly controlled administrator/synchronization role. Enable versioning and audit writes to the discovery/JWKS objects. A write compromise of either object can compromise every AWS role trusting this issuer. After changing GitLab's issuer setting, run GitLab's `ci:validate_id_token_configuration` task and independently validate the public discovery and JWKS endpoints. Revalidate this behavior after GitLab upgrades.

Only expose the two OIDC resources required by AWS:
- `/.well-known/openid-configuration`
- The exact JWKS path advertised by that document (normally `/oauth/discovery/keys`)

Do not expose the GitLab UI, API, repository endpoints, or runner endpoints as part of this OIDC-only public surface. Protect the discovery document against unauthorized modification; control of it controls which signing keys AWS trusts.

AWS IAM provider URLs must use HTTPS, must be publicly reachable, and must not include a port. The issuer URL, token `iss`, discovery document `issuer`, and provider URL must match exactly. The Terraform module rejects non-HTTPS URLs, ports, query strings, fragments, and trailing slashes.

## Terraform modules

- `terraform/modules/iam-oidc-provider`: registers the public issuer once.
- `terraform/modules/iam-gitlab-oidc-role`: creates trust-only per-workload roles with exact audience and subject conditions; permissions are attached separately through reviewed policies.

The issuer hostname and actual project/ref subjects remain deployment inputs and are intentionally not hardcoded in this generic repository.

## AWS trust-policy claim support

For GitLab Self-Managed and GitLab Dedicated, AWS IAM supports only the `sub` and `aud` claims as trust-policy condition keys. Claims such as `namespace_id`, `project_id`, `ref_protected`, and `pipeline_source` are not supported for these issuers. The reusable role module therefore uses exact `StringEquals` checks on `aud` and `sub` only. Pin the project path and branch/tag in `sub`, then enforce protected refs and deployment approvals in GitLab itself.

## GitLab CI job pattern

```yaml
assume_aws_role:
  image: amazon/aws-cli:2
  id_tokens:
    AWS_ID_TOKEN:
      aud: sts.amazonaws.com
  script:
    - >
      aws sts assume-role-with-web-identity
      --role-arn "$AWS_ROLE_ARN"
      --role-session-name "gitlab-$CI_PROJECT_ID-$CI_PIPELINE_ID"
      --web-identity-token "$AWS_ID_TOKEN"
      --duration-seconds 3600
```

The returned credentials should be exported only within the job environment and must not be printed or persisted as artifacts. Protect deployment environments and restrict role trust to protected refs. Use separate roles and policies for plan, AMI build, and deployment where their permissions differ.

## Pre-activation checks

1. Confirm the exact public issuer URL and token `iss` from a non-production GitLab test job.
2. Fetch the public discovery document and verify `issuer` exactly matches the configured issuer URL.
3. Fetch the advertised `jwks_uri` from an unauthenticated public network and verify it contains the active signing key.
4. Confirm HTTPS certificate chain, no redirects to private endpoints, low response latency, and key-rotation synchronization.
5. Confirm exact `sub` values emitted for the allowed project and protected branch/tag; verify GitLab branch/tag protection independently.
6. Run GitLab's `ci:validate_id_token_configuration` task after configuring a custom issuer.
7. Only then create the IAM provider and role in an explicitly authorized AWS change.

No AWS provider, IAM provider, or IAM role is created by this offline preparation.
