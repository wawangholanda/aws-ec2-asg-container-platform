# IAM policy and OIDC security review — offline preparation

Status: **OPEN — no policy in this directory is approved for attachment.** This is a static review of repository templates. It does not claim AWS IAM Access Analyzer validation; no AWS account or API is used in this workflow.

## Current policy status

| Policy | Current state | Remaining action |
|---|---|---|
| gitlab-runner-asg.json | ASG write actions are scoped to the placeholder ASG ARN and require `autoscaling:ResourceTag/Service=yourservice`; launch-template version creation is scoped to the placeholder launch-template ARN; SSM writes/reads are scoped to the service parameter path. Terraform guarantees the Service tag and propagates it to instances. Describe-only actions are separated and use Resource "*" where AWS requires it. ARNs are pinned to ap-southeast-3 and use an explicit account placeholder. | Replace `__AWS_ACCOUNT_ID__`, service and resource-name placeholders. Verify each action against the current service authorization reference and actual CI command sequence. |
| gitlab-runner-ssm.json | Application deployment only: restricted SSM SendCommand, deployment metadata, target/instance discovery, listener-rule switching, and the ASG/launch-template operations required for AMI rollout. ASG scaling-policy and scheduled-action administration is excluded and reserved for `gitlab-runner-asg.json`. ELB reads are separated from listener-rule and target deregistration mutations; `DeregisterTargets` is scoped to the four Service-tagged blue/green target groups. ASG and launch-template mutations are scoped. SSM SendCommand is restricted to the account-owned EC2ContainerPlatform-Deploy-v1 document and instances tagged for the service. ASG mutations require the Service ownership tag; listener-rule mutations require the same tag. ARNs are pinned to ap-southeast-3. | Replace account, service-slug, platform-name and resource placeholders. Finish CI validation of the caller and host scripts; publish the custom SSM document with a separate administrative role; set the pinned document version `1`; build/test the AMI with its root-owned entrypoint; verify SSM Agent 3.3.2746.0 or later and test rejection of arbitrary command input. Verify Service tags on ASG instances and listener rules in an authorized AWS test. |
| packer-ami-builder.json | **NOT ATTACHABLE.** No mutating action uses a global Resource "*". RunInstances is split across the required AMI, subnet, security-group, key-pair, instance, volume, network-interface and source-snapshot resources. Source AMI/snapshot ownership is restricted to Canonical; subnet, SG and key pair use exact placeholders; instance/volume/ENI creation is tag-, subnet/VPC- and instance-type-constrained; stop/terminate/CreateImage require Packer tags. Post-create AMI/snapshot tags are limited to already-tagged Packer images. DeleteVolume, DeregisterImage and DeleteSnapshot failure-cleanup permissions are restricted to Packer-owned tagged resources. Only the six Describe APIs observed in the configured plugin flow retain Resource "*": DescribeRegions, DescribeImages, DescribeInstances, DescribeSubnets, DescribeSecurityGroups and DescribeVolumes. | Replace account, subnet, VPC, SG and key-pair placeholders. The exact v1.8.3 plugin source has been reviewed for RunInstances TagSpecifications, CreateImage tagging, post-create AMI/snapshot tagging and failure cleanup. Validate each action/resource pair using IAM Access Analyzer and an approved disposable-account build, including failed-build cleanup, before attachment. |
| ec2-parameter-store-read.json | Parameter reads are restricted to the service hierarchy and pinned to ap-southeast-3. Its KMS Decrypt statement is scoped to one customer-managed key placeholder, regional SSM via `kms:ViaService`, and the exact production/staging environment plus runtime/registry-auth SecureString parameter ARNs via the Parameter Store encryption context. | Replace account/service/key placeholders. Ensure the CMK key policy allows the instance role and verify runtime parameter types/paths. |
| Terraform EC2 runtime role | Customer-managed KMS decrypt is constrained by regional SSM `kms:ViaService` and an exact `kms:EncryptionContext:PARAMETER_ARN` allowlist containing only staging and production app environment parameters. Terraform rejects wildcard parameter ARNs and blocks a KMS-enabled role with an empty parameter allowlist. | Verify rendered parameter ARNs and the CMK key policy during AWS integration; do not grant decrypt access to image, version, runtime metadata, or deployment-state parameters. |

The IAM policy placeholder `yourservice` maps to Terraform `var.service_name` (the consumer repository slug). The placeholder `your-platform-name` maps to Terraform `var.name` and is used in ALB and target-group resource names. They are intentionally separate inputs; do not assume the values are identical.

All resource ARN templates now pin the target Region to `ap-southeast-3`. `__AWS_ACCOUNT_ID__` and service/resource labels are deliberate template tokens, not deployable account IDs. Render them to exact values and review the rendered policies before attachment. AWS-owned public SSM documents intentionally omit the account ID in their ARN.

## Packer builder contract and remaining IAM work

The Packer EBS template now requires a pre-created builder security group and pre-created SSH key pair. It no longer asks Packer to create/delete security groups, modify ingress rules, or create/delete EC2 key pairs. It enforces IMDSv2 on the temporary builder, encrypts its 16-GiB gp3 root volume, and applies the same Packer ownership tags to the instance and root volume. The Amazon plugin is pinned exactly to 1.8.3 and the Packer CLI to 1.16.3; CI verifies the CLI archive checksum and initializes the exact plugin version.

The builder contract is:
- A dedicated public subnet in the selected VPC.
- A dedicated security group whose inbound SSH rule is restricted to the GitLab runner's fixed public egress IP (preferably /32). Egress is restricted to required package repositories/endpoints.
- A pre-created EC2 key pair; the private key is materialized only for the job from a protected/masked CI secret, with restrictive file permissions and cleanup.
- A Canonical Ubuntu 24.04 EBS/HVM source AMI selected by owner ID 099720109477, architecture and name filter.
- An explicitly supplied instance type and service/build tags.
- A temporary builder instance, an EBS-backed AMI and its snapshots; Packer terminates the temporary instance after image creation.

The remaining policy must not be guessed as one broad EC2 permission. In particular:
- RunInstances is split across each required EC2 resource type. The policy scopes the source AMI and source snapshots to Canonical owner ID 099720109477, the exact subnet/security group/key-pair name, and ephemeral instance/volume resources constrained by request tags. Network-interface authorization is constrained by exact subnet and VPC ARNs and public-IP association.
- Instance type is currently allow-listed to t4g.small (ARM64) and t3.small (x86_64). Changing the build instance size requires a reviewed policy update.
- StopInstances, TerminateInstances and CreateImage are scoped to instances tagged ManagedBy=Packer and Platform=ec2-container-platform. New AMIs and snapshots require the same ownership tags. Failure cleanup additionally permits DeleteVolume only for tagged Packer volumes, DeregisterImage only for tagged Packer AMIs, and DeleteSnapshot only for tagged Packer snapshots.
- CreateTags is split by lifecycle: RunInstances/CreateImage tag specifications are limited to their corresponding resource types and CreateAction values, while Packer's post-create metadata-tag step is limited to already-tagged Packer AMIs/snapshots. Tag keys are allow-listed.
- Describe-only actions remain separate and use Resource "*" where EC2 does not support resource-level authorization.
- Remaining checks: replace the exact account/subnet/VPC/security-group/key-pair placeholders; verify the pinned plugin's runtime API calls and TagSpecifications; run IAM Access Analyzer and an approved disposable-account build including failed-build cleanup. The policy remains NOT ATTACHABLE until those checks pass.

Do not attach this policy or enable the AWS Packer job until resource scoping is complete and AWS IAM Access Analyzer plus an approved disposable-account permission test have passed.

## OIDC trust policy review

The reusable GitLab role module:
- Requires a canonical HTTPS issuer URL with no port, query, fragment or trailing slash.
- Requires the AWS audience to be exactly sts.amazonaws.com.
- Requires exact GitLab project_path subjects for branch/tag refs and rejects wildcard characters.
- Checks that the supplied provider ARN corresponds to the same issuer URL.
- Uses StringEquals for both aud and sub with sts:AssumeRoleWithWebIdentity.
- Creates trust-only roles; the module has no inline-permissions input or policy attachment resource.
- Caps GitLab CI role sessions at 3600 seconds.
- The OIDC provider accepts only the singleton `sts.amazonaws.com` audience; workload permissions must be attached separately through reviewed, narrowly scoped policies.

The actual issuer, exact project/ref subjects and separate permission policies remain integration inputs. The reusable OIDC role module is trust-only and cannot accept arbitrary inline permission JSON. Attach separately reviewed, narrowly scoped policies to each workload role; do not attach one union policy to all GitLab jobs.

For GitLab Self-Managed and Dedicated, AWS supports only aud and sub as trust-policy condition keys. Do not rely on namespace_id, project_id, ref_protected, pipeline_source or other claims for AWS authorization. Use exact project_path subjects and separately enforce protected branches/tags and deployment approvals in GitLab.

For a private self-managed GitLab instance, AWS must be able to retrieve a public discovery document and the JWKS URL it advertises. The token iss, discovery issuer and registered provider URL must match exactly. The non-public-instance workaround requires hosting both documents at a public HTTPS location, setting GitLab's ci_id_tokens_issuer_url to that public issuer, publishing a discovery JSON with a public jwks_uri, and keeping the JWKS synchronized with GitLab signing-key rotation. This setting changes the token iss claim only; it does not rewrite the discovery document. Protect the public objects against modification and allow public GET only to the exact discovery/JWKS objects. GitLab UI/API can remain private. See the GitLab AWS OIDC guide and AWS IAM OIDC provider prerequisites.

## Required role separation

Use short-lived GitLab OIDC credentials and separate roles for:
- Validation: read-only inspection and non-mutating checks.
- AMI builder: temporary Packer EC2/network/image permissions only; policy has no global Resource "*" on mutating actions but remains not attachable until exact resource placeholders and AWS validation are complete.
- Deployment: exact service ASG, launch-template, listener-rule, target-group and SSM deployment-state permissions.
- Administrative ASG operations: only explicitly selected instance-type, target-tracking and scaling operations; scaling-policy and schedule APIs are isolated in `gitlab-runner-asg.json` and prohibited from the application SSM policy.

The current offline repository does not define or provision a GitLab AWS validation role; GitHub Actions performs repository validation without AWS credentials. If a future GitLab validation role is introduced, it must be read-only and must not inherit AMI, deployment, IAM, or OIDC administration permissions. The reusable OIDC role module is trust-only, and the offline policy validator rejects every `iam:` action in workload policy templates.

Never use a permanent AWS access key in GitLab CI. Never attach the union of all policies to one shared runner role.

## Validation coverage and limitations

The GitHub Actions security workflow runs:
1. GitHub Actions supply-chain guardrails (full-SHA action pins, read-only token permissions, immutable scanner image digests, and protected GitLab mirror guard).
2. GitLab OIDC contract checks (issuer, audience, exact subject pattern, provider ARN match and policy JSON).
3. The repository's offline IAM JSON validator.
4. tfsec and Checkov over the Terraform tree using pinned container digests (no release API lookup).

The IAM JSON validator checks JSON structure, prevents non-read actions from sharing wildcard resources in the deployment policies, rejects wildcard Region/account components in scoped ARNs, enforces ASG and listener-rule Service ownership conditions against the Terraform tag/propagation contract, checks the restricted SSM operation allowlist and the Packer-installed root-owned host entrypoint, and warns on unresolved placeholders and the deliberately unattachable Packer policy. The EC2 Parameter Store read policy now grants kms:Decrypt only on the designated CMK and only when the Parameter Store PARAMETER_ARN encryption context matches the two environment parameters; the key policy must also authorize the instance role. It does not prove AWS authorization correctness. Checkov does not scan the standalone IAM JSON policy directory. AWS IAM Access Analyzer policy validation and an approved permission test remain required during later AWS integration.

Static CI does not approve any IAM policy for attachment or replace AWS IAM Access Analyzer validation.

## Deferred until AWS integration

The following values intentionally remain unresolved:
- AWS account ID token `__AWS_ACCOUNT_ID__` and exact resource ARNs.
- Exact service/repository path and SSM parameter path.
- ASG, launch-template, ALB listener-rule, target-group and KMS key identifiers.
- Exact GitLab project path and protected branch/tag subjects.
- Public OIDC issuer hostname and discovery/JWKS endpoint.
- Public ALB WAF Web ACL ARN and its managed rule/rate-limit configuration.
- Approved VPC endpoint/egress rules and any cross-region log replication destination.
- Packer subnet, security-group ID, key-pair name, runner SSH egress CIDR, and exact AMI build instance type.

These are deployment inputs, not values to guess in this generic template repository. No AWS identity provider, role, policy attachment, or infrastructure resource has been created by this offline work.


## Deployment policy action/resource audit (12 December 2026)

A static action-to-resource review is documented in [DEPLOYMENT-IAM-ACTION-RESOURCE-AUDIT.md](DEPLOYMENT-IAM-ACTION-RESOURCE-AUDIT.md). The review covers the EC2, Auto Scaling, Systems Manager and ELBv2 Service Authorization References.

- The `ec2:CreateLaunchTemplateVersion` permission uses the supported `launch-template` resource type and an exact launch-template ARN placeholder.
- Auto Scaling write actions use the supported `autoScalingGroup` resource type and require `autoscaling:ResourceTag/Service=yourservice`. Terraform now guarantees this tag on the ASG and propagates it to instances.
- SSM parameter actions use the supported `parameter` resource type and explicit parameter ARNs.
- SSM `SendCommand` uses the supported SSM document and instance resource types. The `ssm:resourceTag/Service` instance condition is supported.
- EC2 Describe, Auto Scaling Describe, SSM command-status read and ELBv2 Describe actions currently use `Resource: "*"` because the Service Authorization Reference lists no resource type for those actions. These are read-only statements; no mutating action in either deployment policy uses a global wildcard resource.
- ELBv2 `ModifyRule` and `SetRulePriorities` use the supported `listener-rule` resource type, public/internal ALB rule ARN patterns, and `aws:ResourceTag/Service=yourservice`.



**Document-version IAM limitation:** AWS Systems Manager `SendCommand` does not support `ssm:DocumentVersion` as a condition key. The caller pins version `1` to prevent accidental alias use, but IAM cannot enforce that version. Therefore the approved document name is versioned (`EC2ContainerPlatform-Deploy-v1`), the deployment role has no document-management permissions, and any future contract revision must use a new document name plus a reviewed IAM/caller update. Never publish a new version under an approved document name.

**SSM Run Command release gate:** the policy template permits only the account-owned `EC2ContainerPlatform-Deploy-v1` document, not AWS-RunShellScript. The schema 2.2 source uses ENV_VAR interpolation, allows only staging/production, four enumerated operations, a constrained image URI/version and a blue/green slot, then invokes the fixed `/usr/local/sbin/ecp-deploy` entrypoint. Packer now installs the root-owned dispatcher and deploy/migrate/health-sync/cleanup helpers. The dispatcher checks the image digest against the Terraform-published `image-repository` runtime parameter. A paired draft platform-cicd PR #5 changes the caller to use this document with a required numeric `--document-version` pin; until reviewed/merged, the current main caller still uses AWS-RunShellScript and must not be used with the restricted policy. Before AWS approval, finish CI validation, publish the document with a separate administrative role, set the protected version variable, build/test the AMI, require SSM Agent 3.3.2746.0 or later, and test all fixed operations in an approved disposable account.

Additional defense-in-depth now implemented in the offline templates: ASG mutations require `autoscaling:ResourceTag/Service=yourservice`; listener-rule mutations require `aws:ResourceTag/Service=yourservice`. Terraform guarantees the shared Service tag on ASG instances and listener rules. Render the actual service slug and verify tags in AWS before attachment. Consolidate the duplicate `ec2:DescribeInstances` read grant if appropriate. These findings and exact action/resource mappings are recorded in the audit document.

This remains a static review only. AWS IAM Access Analyzer, account-specific ARN rendering, permission tests and owner approval are still required. No AWS resources or IAM permissions have been created or attached.
