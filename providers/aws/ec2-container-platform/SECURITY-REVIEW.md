# EC2 container platform — pre-AWS security review

Status: **OPEN — both implementation PRs are merged to `main`; AWS Go gate is still not approved.** This document distinguishes merged/offline-validated controls from decisions that still require account-specific inputs or owner approval.

No AWS credentials, APIs, plan, apply, or resource creation are used by the offline validation workflows. The ordered owner checklist is in [PRE-AWS-EXECUTION-CHECKLIST.md](PRE-AWS-EXECUTION-CHECKLIST.md).

## Latest offline CI result

Both implementation PRs were merged on 13 December 2026:

- `platform-infrastructure` PR #2 merged to `main` as `e1bd300aa26047b85a7180a695cc45f793e0c325`.
- `platform-cicd` PR #5 merged to `main` as `44559ea1e786ae77dbcaa54749d107cdcb074ec5`.

The final PR-head validation passed before merge. The post-merge `main` runs were also rechecked on 13 December 2026 and all completed successfully:

- `platform-infrastructure`, commit `85d070f7a1420c8950e43bee9dcbeb503967af80`: [Terraform Validation #316](https://github.com/platform-infra-lab/platform-infrastructure/actions/runs/49070949199), [Terraform Security Scan #568](https://github.com/platform-infra-lab/platform-infrastructure/actions/runs/49070949187), and [GitLab sync #106](https://github.com/platform-infra-lab/platform-infrastructure/actions/runs/49070949198) — all successful. The validation matrix passed existing-VPC, new-VPC, GitLab OIDC module and production-stack Terraform validation, ShellCheck/Packer validation, and boot-reconciliation/termination-drain tests. The security workflow passed offline IAM/workflow validation and tfsec/Checkov.
- `platform-cicd`, commit `44559ea1e786ae77dbcaa54749d107cdcb074ec5`: [Pre Commit #128](https://github.com/platform-infra-lab/platform-cicd/actions/runs/49070788915), [Restricted SSM Deployment Validation #28](https://github.com/platform-infra-lab/platform-cicd/actions/runs/49070788992), and [GitLab sync #80](https://github.com/platform-infra-lab/platform-cicd/actions/runs/49070788927) — all successful. Pre-commit, ShellCheck, offline SSM caller/document contract, and Bash syntax checks passed.

These are offline/source-validation results only. No AWS credentials, AWS APIs, Terraform plan/apply, AMI build, SSM document publication, or resource creation were used. They do not validate live IAM behavior, GitLab OIDC reachability, AWS networking, or the ASG lifecycle. Recheck the main-branch runs immediately before any future AWS activity.

Packer enforces SSM Agent 3.3.2746.0 or later at image build time. A successful static/offline gate is not approval to create AWS resources.

The pipeline now pins GitHub Actions to full commit SHAs, uses immutable image digests for tfsec and Checkov, verifies the Packer CLI archive against HashiCorp SHA256SUMS, and exactly pins the Amazon plugin. A standard library validator checks action SHA pins, read-only token permissions, scanner image digests, and the protected GitLab mirror workflow. The Terraform Docs action source is SHA-pinned; its embedded Quay image remains version-tagged at 1.4.1 rather than digest-pinned, a low-priority docs-only residual.

A successful static/offline gate is not approval to create AWS resources.

## Implemented in the current preparation branch

- Public and internal ALBs support ACM HTTPS listeners; HTTP redirects to HTTPS when certificates are configured.
- Production composition requires region-matching ACM certificate ARNs and enables ALB deletion protection.
- ALB invalid-header dropping is enabled by default.
- Both ALBs have access logging enabled. A dedicated S3 bucket uses SSE-S3 (required for ALB log delivery), Block Public Access, BucketOwnerEnforced ownership, versioning, and 365-day retention. Its own S3 server-access logs go to a separate terminal audit bucket with the same protections and retention.
- Public ALB requires the ARN of an existing regional WAFv2 Web ACL and Terraform associates it. The Web ACL's managed rule groups, rate-based rules, logging and capacity/cost remain owner-supplied controls; the stack does not create a WAF policy.
- New-VPC composition enables VPC Flow Logs for all traffic to a KMS-encrypted CloudWatch log group with 365-day retention.
- ALB security groups egress only to application target ports; the internal ALB additionally reaches the dedicated health-agent port. Instance security-group egress is empty by default and must be explicitly configured for approved destinations.
- The ASG attaches only the dedicated Health Target Group.
- Lambda termination-drain controls include active X-Ray tracing, reserved concurrency, an encrypted SQS dead-letter queue, a KMS-encrypted environment, and a KMS-encrypted CloudWatch log group with 365-day retention.
- Launch Template enforces IMDSv2 and a response hop limit of 1. Containers must not inherit the host instance role; use workload-specific credentials where required.
- S3 Terraform backend uses native S3 lockfile support; DynamoDB locking is not configured.
- Packer uses a pre-created dedicated builder security group and SSH key pair. Its IAM policy splits RunInstances permissions across required resource types, constrains the source AMI/snapshots to Canonical, restricts subnet/SG/key pair by exact placeholders, constrains temporary instance/volume/ENI creation with tags and instance types, and scopes Stop/Terminate/CreateImage plus failed-build DeleteVolume/DeregisterImage/DeleteSnapshot to Packer-tagged resources. Its broad-resource read access is limited to the six Describe APIs observed in the configured plugin path. Post-create AMI/snapshot tagging is separately scoped to already-tagged Packer images. The template disables force deregistration/deletion of pre-existing AMIs. The temporary builder enforces IMDSv2 and uses an encrypted gp3 root volume. Packer CLI 1.16.3 is checksum-verified in CI and Amazon plugin 1.8.3 is exactly pinned. The policy remains blocked pending actual IDs, Access Analyzer and disposable-account build/cleanup tests.
- Deployment IAM templates pin resource ARNs to ap-southeast-3, use an explicit account placeholder, and separate read-only Describe permissions from scoped mutations where required. The SSM deployment policy now permits only the account-owned `EC2ContainerPlatform-Deploy-v1` document; its schema 2.2 contract uses ENV_VAR interpolation and four enumerated operations. The paired platform-cicd PR #5 is now merged to `main`; its caller uses the immutable `EC2ContainerPlatform-Deploy-v1` document and pins numeric document version `1`. The caller/document source contract is validated offline. The document has not been published in AWS, and the AMI/SSM runtime behavior has not been tested; do not enable deployment until those AWS-side gates are approved and completed. Packer now installs a root-owned `/usr/local/sbin/ecp-deploy` dispatcher and fixed operation helpers; the dispatcher checks the image digest against a Terraform-published service repository allowlist. These controls are offline source only until CI tests, AMI build, document publication and approved AWS execution checks pass.
- The EC2 runtime Parameter Store policy grants KMS Decrypt only on the designated CMK and only for the production/staging app environment SecureStrings plus the Harbor `runtime/registry-auth` SecureString, using exact Parameter Store encryption-context ARNs.
- CI validates Terraform format/init/validate, offline mock tests, Lambda tests, ShellCheck, Packer syntax, IAM JSON guardrails, GitHub Actions supply-chain guardrails, tfsec and Checkov without AWS API calls. Third-party actions are pinned to full commit SHAs; tfsec and Checkov containers use immutable digests.

## Remaining AWS Go-gate requirements

| Area | Current state | Required before AWS deployment |
|---|---|---|
| Existing VPC Flow Logs | New-VPC module creates encrypted Flow Logs. Existing-VPC composition does not manage the supplied VPC's Flow Logs. | Verify the supplied VPC has Flow Logs enabled and retained; capture evidence in the deployment record. |
| WAF policy | Public ALB association requires an external Web ACL ARN. | Create/review a regional Web ACL with AWS managed rule groups, rate-based protection, logging and an agreed cost budget. Supply its ARN. |
| KMS key policies | Lambda, CloudWatch Logs and Flow Logs accept customer-managed key ARNs; the EC2 runtime role has a narrowly scoped Decrypt statement for environment SecureStrings. | Ensure key policies allow the relevant service principals and the runtime role only the necessary operations. Confirm the Parameter Store CMK key policy allows the instance role and the encryption-context condition matches the actual parameter ARNs. Confirm keys are in the same Region. |
| Instance egress | Deny-by-default until explicit rules are supplied. | Add only approved egress destinations, preferably VPC endpoint security groups for SSM and other AWS APIs. Do not open unrestricted egress to make bootstrap work. |
| Lambda code signing | Not configured because no signing profile or signed-artifact pipeline exists. | Keep AWS deployment blocked until signed Lambda artifacts and a code-signing config are implemented, or approve a documented exception. |
| Lambda VPC attachment | Not configured: function calls AWS public control-plane APIs and has no private VPC dependency. | Reassess if the function later needs private endpoints/resources; do not attach it to a VPC without the required endpoint and egress design. |
| Packer IAM policy | **NOT ATTACHABLE**; global Resource "*" remains only on read-only Describe APIs. Mutating actions use per-resource ARNs and supported conditions, but still contain integration placeholders. | Replace account/subnet/VPC/SG/key-pair placeholders, confirm plugin TagSpecifications/runtime API calls, then validate with IAM Access Analyzer and an approved disposable-account build including failure cleanup. |
| Packer network/SSH inputs | Template now requires a pre-created builder SG and key pair. | Create dedicated resources in the approved test VPC; restrict SSH ingress to runner egress /32; store private key only as a protected CI secret. |
| GitLab OIDC | Trust module enforces HTTPS issuer, exact audience and exact subject values. | Publish a reachable discovery/JWKS endpoint whose issuer matches token iss; supply exact project/ref subjects. Keep GitLab UI/API private. |
| Restricted SSM deployment | Policy and schema 2.2 document template use a fixed root-owned deployment entrypoint, ENV_VAR interpolation, four enumerated operations, exact image-repository digest validation, candidate-image/version matching for migrations, and target deregistration checks before cleanup. Caller PR #5 is merged and pins document version `1`; AWS document and AMI are not yet published/tested. | Publish document via separate admin role; build/test AMI and verify root ownership; verify the AMI's SSM Agent version check passes; test parameter rejection and each fixed operation in an approved disposable account. |
| IAM policy validation | Offline JSON validator only. | Run IAM Access Analyzer policy validation and permission tests in an explicitly approved AWS test account before attachment. |
| Account-specific identifiers | Account ID, ASG, launch-template, listener-rule, target-group, KMS and SSM service path values remain placeholders. | Render the account/service/resource tokens to exact values and review the resulting policies before attaching roles. |

## Narrow scanner exceptions

The security workflow does not use blanket skips. Current exceptions are limited to specific design constraints:

- HTTP target groups: HTTP is the current application contract behind private ALBs; target ingress is restricted to ALB security groups. Use HTTPS target protocol where the application supports it.
- Public ALB ingress and public-facing status: expected for the internet-facing frontend ALB; application instances have no public IP and are not directly internet-accessible.
- S3 access-log SSE-S3: AWS ALB and S3 server-access log delivery require SSE-S3; SSE-KMS is not supported for these destinations.
- S3 cross-region replication and event notifications: deferred because no DR destination or event consumer has been selected. These are not treated as completed controls.
- S3 terminal audit bucket logging: the destination bucket intentionally does not log to itself, avoiding recursive delivery.
- SSM String metadata: runtime ports, paths, target-group ARNs and deployment pointers are non-secret values. Module validation requires an explicit customer-managed KMS key for SecureString.
- Flow Logs Describe permissions: only read-only Describe APIs use Resource "*" where AWS does not support resource-level authorization; write actions are scoped to the Flow Logs log group.
- Lambda VPC attachment and code signing: scoped exceptions with explicit deployment blockers, not blanket acceptance.

## Release gate

- [x] Terraform Format and all Terraform validation matrix jobs pass on the Packer hardening head.
- [x] tfsec and Checkov pass on the Packer hardening head; remaining skips are narrow and documented.
- [x] Latest IAM template region/account scoping changes pass CI.
- [ ] WAF Web ACL policy, logging and cost approved; exact ARN supplied.
- [ ] Existing VPC Flow Logs verified.
- [ ] KMS key policies validated for Lambda, SQS, CloudWatch Logs and Flow Logs.
- [ ] Instance egress destinations approved and configured.
- [x] Packer policy no longer has global Resource "*" on mutation permissions; RunInstances resources, post-create tags and failure-cleanup actions are scoped in the template.
- [ ] Packer resource placeholders replaced with approved test-account identifiers and reviewed.
- [ ] Packer IAM policy validated with IAM Access Analyzer and a disposable-account build/cleanup test.
- [x] Packer CLI 1.16.3 checksum verification and exact Amazon plugin 1.8.3 initialization pass in the latest CI run. Packer does not provide a generated dependency lockfile; the exact plugin version is pinned in HCL.
- [x] GitHub Actions action references are pinned to full commit SHAs; tfsec and Checkov scanner images are pinned by digest; workflow supply-chain guardrails pass.
- [ ] GitLab OIDC discovery/JWKS reachability and exact subject claims tested.
- [ ] Restricted SSM document published, document version `1` pinned in caller, and fixed host deployment entrypoint validated in an AMI and approved AWS test.
- [ ] IAM Access Analyzer validation completed in an approved AWS test account.
- [ ] Explicit authorization obtained before any AWS plan/apply or resource mutation.

A passing static scan is not proof of AWS authorization correctness or production readiness.


## Deployment IAM action/resource audit — 12 December 2026

The static action/resource mapping for `gitlab-runner-asg.json` and `gitlab-runner-ssm.json` is documented in `iam/DEPLOYMENT-IAM-ACTION-RESOURCE-AUDIT.md`.

- No mutating action in either policy currently uses a global `Resource: "*"`. Remaining global wildcards are read-only Describe/list/status actions for which the AWS Service Authorization Reference exposes no resource type.
- EC2 launch-template version creation, Auto Scaling mutations, SSM parameter operations, SSM document/instance command execution, and ELB listener-rule mutations use their supported resource types and scoped ARN patterns.


**Document-version IAM limitation:** AWS Systems Manager `SendCommand` does not support `ssm:DocumentVersion` as a condition key. The caller pins version `1` to prevent accidental alias use, but IAM cannot enforce that version. Therefore the approved document name is versioned (`EC2ContainerPlatform-Deploy-v1`), the deployment role has no document-management permissions, and any future contract revision must use a new document name plus a reviewed IAM/caller update. Never publish a new version under an approved document name.

- **SSM caller migration is merged; AWS publication/runtime validation remains a release blocker:** `platform-cicd` main now calls only the account-owned `EC2ContainerPlatform-Deploy-v1` document and pins numeric version `1`. The infrastructure main branch contains the matching schema 2.2 document and Packer's root-owned fixed-operation entrypoint. The SSM document has not been published, the AMI has not been built/tested in AWS, and live IAM/SSM behavior remains unverified. Do not enable AWS deployment until those gates pass.
- ASG and listener-rule ownership-tag conditions are now implemented in the IAM templates and statically matched to Terraform tag propagation. Remaining work is account-side verification and removal of the duplicate EC2 DescribeInstances grant if convenient.

The audit is based on AWS Service Authorization Reference and Systems Manager Run Command documentation. It is not an IAM Access Analyzer result. Exact identifiers, SSM document publication, protected numeric caller version, AMI build, account-side validation and explicit approval remain outstanding.
