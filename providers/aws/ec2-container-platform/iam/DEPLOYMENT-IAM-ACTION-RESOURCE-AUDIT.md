# Deployment IAM action/resource audit

Status: **STATIC AUDIT COMPLETE — policies remain unapproved for attachment.** Reviewed against the AWS Service Authorization Reference for EC2, Auto Scaling, Systems Manager, and Elastic Load Balancing V2. This is documentation and policy-template review only; no AWS credentials, API calls, Access Analyzer run, or resource changes were used.

## Scope

- `iam/policies/gitlab-runner-asg.json`
- `iam/policies/gitlab-runner-ssm.json`

Region templates remain pinned to `ap-southeast-3`; account, service, ASG, launch-template, ALB and listener-rule identifiers are intentionally unresolved placeholders.

## Action/resource mapping

| Policy action | Resource support in AWS reference | Current policy mapping | Audit result |
|---|---|---|---|
| `ec2:CreateLaunchTemplateVersion` | `launch-template*`; resource ARN supported. | Exact launch-template ARN placeholder. | Correct resource type and scope. Keep exact LT ARN; do not broaden to all launch templates. |
| `ec2:DescribeImages`, `DescribeInstanceTypes`, `DescribeLaunchTemplateVersions`, `DescribeLaunchTemplates`, `DescribeInstances`, `DescribeInstanceStatus`, `DescribeSubnets`, `DescribeSecurityGroups`, `DescribeVpcs`, `DescribeVolumes`, `DescribeSnapshots`, `DescribeAvailabilityZones` | These Describe/List operations do not provide resource-level authorization in the Service Authorization Reference. | `Resource: "*"`. | Expected broad read scope; retain separate from mutating statements. |
| `autoscaling:DescribeAutoScalingGroups`, `DescribeInstanceRefreshes`, `DescribeScheduledActions` | No resource type; resource-level authorization is unavailable. | `Resource: "*"`. | Expected broad read scope. Consider API request filters/names in the caller, but they do not replace IAM authorization. |
| `autoscaling:UpdateAutoScalingGroup`, `StartInstanceRefresh`, `RollbackInstanceRefresh` | `autoScalingGroup*` resource supported; resource-tag condition keys are available. | Exact ASG ARN pattern plus `autoscaling:ResourceTag/Service=yourservice`. | Resource type and ownership condition are now enforced. Terraform stack sets `Service=var.service_name`; ASG tags propagate to instances and the Launch Template also tags instances. Replace `yourservice` consistently during integration. |
| `autoscaling:PutScalingPolicy`, `DeletePolicy`, `PutScheduledUpdateGroupAction`, `DeleteScheduledAction` | `autoScalingGroup*` resource supported; resource-tag condition keys are available. | Exact ASG ARN pattern plus `autoscaling:ResourceTag/Service=yourservice`. | Resource type and ownership condition are now enforced; Terraform statically guarantees the ASG tag. |
| `ssm:GetParameter`, `ssm:PutParameter` | `parameter*` resource supported. | Explicit service parameter ARNs, including exact `deployment/state` read access for the EC2 runtime role and read/write access for the deployment caller. | Correct resource type and scope. The host dispatcher reads the active-slot state; the deployment coordinator reads the previous state and writes the new/rollback state. Both policies now grant only the required exact parameter ARN. Keep all other writes limited to enumerated metadata parameters; avoid wildcard writes. |
| `ssm:SendCommand` on document | `document*` resource supported. AWS-owned public document ARN uses an empty account component. | `arn:aws:ssm:ap-southeast-3:__AWS_ACCOUNT_ID__:document/EC2ContainerPlatform-Deploy-v1`. | ARN form and document resource type are correct. **Security blocker addressed in template:** the policy now references the account-owned `EC2ContainerPlatform-Deploy-v1` document rather than AWS-RunShellScript. The checked-in schema 2.2 document accepts only staging/production, four enumerated operations, a constrained image URI/version and a blue/green slot; it uses `ENV_VAR` interpolation and calls only `/usr/local/sbin/ecp-deploy`. The Packer source now installs a root-owned dispatcher and fixed deploy/migrate/health-sync/cleanup helpers. The dispatcher checks the immutable image digest against a service-specific `image-repository` SSM parameter before dispatching. |
| `ssm:SendCommand` on instances | `instance` resource supported; `ssm:resourceTag/<key>` and `aws:ResourceTag/<key>` conditions are available. | EC2 instance ARN pattern plus `ssm:resourceTag/Service=yourservice`. | Correct resource type and supported condition key. Confirm every eligible ASG instance receives this tag and that no unrelated principal can retag instances. |
| `ssm:GetCommandInvocation`, `ssm:ListCommandInvocations` | No resource type in the Service Authorization Reference. | `Resource: "*"`. | Expected broad read scope for command execution status. Keep read-only and separate. |
| `ec2:DescribeInstances` | No resource type. | `Resource: "*"`. | Expected read-only discovery permission. It appears in two statements in the SSM policy; consolidate only if useful, not required for authorization correctness. |
| `elasticloadbalancing:DescribeTargetHealth`, `DescribeRules` | No resource type. | `Resource: "*"` in both the ASG and SSM policies. | Required read-only wildcard: these ELBv2 actions do not support resource-level authorization. The dedicated health target group is selected by the API request, not by an IAM resource ARN. |
| `elasticloadbalancing:ModifyRule`, `SetRulePriorities` | `listener-rule/app*` (and network listener-rule where applicable); resource-tag condition keys are available. | Explicit public and internal ALB listener-rule ARN patterns plus `aws:ResourceTag/Service=yourservice`. | Correct resource type and ownership condition. Both Terraform listener-rule modules apply the shared `local.tags`, which now always includes `Service=var.service_name`. Replace placeholders consistently and verify actual rule tags in AWS. |

## Findings and required disposition

### F-01 — SSM Run Command restricted-document release gate (HIGH)

The previous policy permitted AWS-RunShellScript and therefore arbitrary privileged shell commands. The policy template has now been changed to allow only the account-owned `EC2ContainerPlatform-Deploy-v1` document. Its source is `ssm-documents/EC2ContainerPlatform-Deploy-v1.json`; it uses schema 2.2, ENV_VAR interpolation, strict parameter patterns and a fixed deployment entrypoint. This removes caller-controlled command text from the document contract.



**Document-version IAM limitation:** AWS Systems Manager `SendCommand` does not support `ssm:DocumentVersion` as a condition key. The caller pins version `1` to prevent accidental alias use, but IAM cannot enforce that version. Therefore the approved document name is versioned (`EC2ContainerPlatform-Deploy-v1`), the deployment role has no document-management permissions, and any future contract revision must use a new document name plus a reviewed IAM/caller update. Never publish a new version under an approved document name.

**Remaining before AWS approval:** review/merge paired platform-cicd PR #5 (caller and host-source CI checks have passed, but the PR remains draft); publish the custom document in the target account using a separate administrative role; set the protected document version `1` in the caller (the document name is versioned; do not update the same name in place); build and test the AMI so the root-owned entrypoint is present; verify the Packer-enforced SSM Agent 3.3.2746.0 minimum; test rejection of arbitrary parameters and each enumerated operation in an approved disposable account. The fixed entrypoint is privileged host code and must remain root-owned and non-writable by the deployment role.

Do not invent the custom document ARN or alter the policy to an uncreated document. The offline contract is now defined, but the policy remains unapproved until the document is published by an administrative role, the caller migration is merged, and an approved AWS test validates the full command sequence.

### F-02 — ASG ownership-tag defense in depth (MEDIUM) — implemented offline

Both deployment IAM policies now require `autoscaling:ResourceTag/Service=yourservice` on every ASG mutation statement. The Terraform stack now makes `Service=var.service_name` mandatory in its shared tag map. The ASG module propagates its tags at launch, and the Launch Template independently applies the shared tags to EC2 instances. This statically aligns the ASG authorization condition with the instance tag used by SSM targeting.

**Remaining before AWS approval:** render the same actual repository/service slug into Terraform inputs and both policy templates, confirm the resulting tags on a disposable ASG/instance, and ensure no unrelated principal can retag those resources. No AWS resource or policy was changed here.

### F-03 — Listener-rule ownership-tag defense in depth (LOW) — implemented offline

`ModifyRule` and `SetRulePriorities` now require `aws:ResourceTag/Service=yourservice`. AWS ELBv2 documents both the `listener-rule/app` resource type and the `aws:ResourceTag/${TagKey}` condition key for these actions. Both Terraform listener-rule modules set `tags = var.tags`; the production stack supplies `local.tags`, which now always includes `Service=var.service_name`.

**Remaining before AWS approval:** render exact ALB/listener/rule ARNs and service slug, then verify the generated listener rules carry the tag in the target account. No AWS resources or policies were created or attached.

### F-04 — Duplicate read permission (LOW / hygiene)

`ec2:DescribeInstances` appears in both `DiscoverTaggedServiceInstances` and `InspectEc2AndLaunchTemplateForAmiRefresh` in the SSM policy. This is redundant but does not increase the effective privilege beyond the same read action on `Resource: "*"`. Consolidate during the next policy cleanup if the two workflows share the same role; otherwise retain separation only if the statements are intended to evolve independently.

## Wildcard assessment

The reviewed `Resource: "*"` statements are read-only actions whose Service Authorization Reference entries have no resource type: EC2 Describe operations, Auto Scaling Describe operations, SSM command-status reads, and ELBv2 Describe operations. No mutating action in these two policy files currently uses a global wildcard resource.

The wildcard segments inside the scoped Auto Scaling and ELB listener-rule ARN patterns are not global `Resource: "*"` grants: they are constrained to the `ap-southeast-3` region, the account placeholder, and the specified resource type/name path. They must still be rendered to actual resource names/IDs before attachment.

## Validation still required

1. Confirm the GitLab job's actual AWS CLI/API call sequence and remove unused permissions.
2. Review/merge the paired caller PR after its CI checks; publish the document with a separate administrative role, pin document version `1` in the caller, build the AMI and test all operations in an approved AWS account.
3. Render the Service tag value consistently; verify ASG/instance tags in an authorized disposable AWS test. The IAM ownership conditions are now present in both policy templates.
4. Render listener-rule ARN placeholders and verify the Service tag on created rules in an authorized AWS test. The IAM condition and Terraform tag contract are now present offline.
5. Replace account/service/resource placeholders with exact values.
6. Run IAM Access Analyzer policy validation and an approved permission test in a disposable AWS account only after explicit authorization.

## Official references

- [EC2 Service Authorization Reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_ec2.html)
- [Auto Scaling Service Authorization Reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_autoscaling.html)
- [Systems Manager Service Authorization Reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_ssm.html)
- [Elastic Load Balancing V2 Service Authorization Reference](https://docs.aws.amazon.com/service-authorization/latest/reference/list_elb-v2.html)
- [Systems Manager Run Command access restrictions](https://docs.aws.amazon.com/systems-manager/latest/userguide/run-command-setting-up.html)
- [SSM Agent root-level command access warning](https://docs.aws.amazon.com/systems-manager/latest/userguide/ssm-agent-restrict-root-level-commands.html)

The policy template no longer grants AWS-RunShellScript. All ASG mutation statements require the Service ownership tag; Terraform statically propagates that tag to ASG instances. Listener-rule mutations also require the Service tag. The custom document and root-owned host entrypoint now exist as offline source. A paired draft platform-cicd PR #5 changes the caller to the custom document and requires a numeric document-version pin; until that PR is reviewed and merged, the current main-branch caller still invokes AWS-RunShellScript and is incompatible with this restricted IAM policy. The AWS document has not been published and no AWS execution has been tested. This audit remains a static mapping review, not an AWS IAM Access Analyzer result and not authorization to attach either policy.
