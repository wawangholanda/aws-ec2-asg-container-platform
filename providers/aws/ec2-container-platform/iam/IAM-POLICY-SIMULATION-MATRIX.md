# IAM policy simulation matrix

Status: **PREPARED OFFLINE — NOT EXECUTED**. This matrix defines the later AWS IAM Policy Simulator / Access Analyzer checks after an explicitly authorized disposable account and exact resource ARNs are available. It does not claim that any permission currently allows or denies an API call in AWS.

## Preconditions

Before simulation:

- Replace `__AWS_ACCOUNT_ID__`, `yourservice`, `your-asg-name`, `your-launch-template-id`, `your-platform-name`, KMS key, subnet, VPC, security-group and key-pair placeholders with approved disposable-account values.
- Render policies exactly as the target principal will receive them. Do not simulate unresolved placeholder ARNs as if they were deployable.
- Supply resource tags and request context matching the real API request. For negative tests, change one condition at a time.
- Test each policy independently and then test the actual role's complete attached-policy set, permissions boundary, session policy and SCP effects. An identity-policy Allow alone does not prove the effective request is allowed.
- Use no production principal or production resource. Do not attach policies as part of this matrix.

## Workload deployment role — `gitlab-runner-ssm.json`

| Test | Action and resource | Context | Expected identity-policy result | Purpose |
|---|---|---|---|---|
| D-01 | `ssm:SendCommand` on account-owned `EC2ContainerPlatform-Deploy-v1` document | Exact document ARN | Allow | Approved immutable document only. |
| D-02 | `ssm:SendCommand` on `AWS-RunShellScript` | AWS-owned shell document ARN | Deny | Prevent arbitrary shell execution. |
| D-03 | `ssm:SendCommand` on tagged service EC2 instance | `ssm:resourceTag/Service=yourservice` | Allow, when paired with D-01 | Target must be a service instance and approved document. |
| D-04 | `ssm:SendCommand` on another service's instance | Different or absent Service tag | Deny | Cross-service isolation. |
| D-05 | `ssm:PutParameter` for staging/production app image and version paths | Exact four approved parameter ARNs | Allow | Deployment metadata scope. |
| D-06 | `ssm:PutParameter` for unrelated path or another environment | ARN outside approved list | Deny | Parameter path isolation. |
| D-07 | `ec2:CreateLaunchTemplateVersion` | Exact approved launch-template ARN | Allow | AMI rollout input update. |
| D-08 | `ec2:CreateLaunchTemplateVersion` | Different launch-template ARN | Deny | Prevent mutation of unrelated templates. |
| D-09 | `autoscaling:UpdateAutoScalingGroup` / `StartInstanceRefresh` | Approved ASG ARN and `autoscaling:ResourceTag/Service=yourservice` | Allow | Service-owned ASG lifecycle. |
| D-10 | Same ASG mutation | Missing or different Service tag | Deny | Ownership-condition enforcement. |
| D-11 | `elasticloadbalancing:ModifyRule` / `SetRulePriorities` | Approved public/internal listener-rule ARN with `aws:ResourceTag/Service=yourservice` | Allow | Blue/green route switch scope. |
| D-12 | Same listener mutation | Other listener rule or missing/different Service tag | Deny | Listener isolation. |
| D-13 | `elasticloadbalancing:DeregisterTargets` | One of four approved blue/green target groups with Service tag | Allow | Controlled target drain. |
| D-14 | Same action | Unrelated target group | Deny | Prevent cross-service deregistration. |
| D-15 | `autoscaling:PutScalingPolicy` / `PutScheduledUpdateGroupAction` | Approved service ASG | Deny under this policy | Administrative scaling permissions are deliberately separated. |

## ASG administration role — `gitlab-runner-asg.json`

| Test | Action and resource | Context | Expected identity-policy result | Purpose |
|---|---|---|---|---|
| A-01 | `autoscaling:PutScalingPolicy` / `DeletePolicy` | Approved ASG ARN and Service tag | Allow | Explicit scaling-policy administration. |
| A-02 | `autoscaling:PutScheduledUpdateGroupAction` / `DeleteScheduledAction` | Approved ASG ARN and Service tag | Allow | Explicit scheduled scaling administration. |
| A-03 | Same actions | Different ASG or missing/different Service tag | Deny | ASG ownership boundary. |
| A-04 | `ec2:CreateLaunchTemplateVersion` | Exact approved LT ARN | Allow | Approved LT update. |
| A-05 | Same action | Other LT ARN | Deny | LT isolation. |
| A-06 | ASG mutating actions | Approved ASG ARN with Service tag | Allow | Verify scoped update/refresh operations. |
| A-07 | ASG mutating actions | Unrelated ASG or no Service tag | Deny | Prevent mutation outside service. |

## Packer AMI builder role — `packer-ami-builder.json`

| Test | Action and resource | Context | Expected identity-policy result | Purpose |
|---|---|---|---|---|
| P-01 | `ec2:RunInstances` with approved Canonical Ubuntu source AMI | Owner `099720109477`, EBS machine image, ap-southeast-3 | Allow only when all required resource authorizations match | Source-image restriction. |
| P-02 | `ec2:RunInstances` with non-Canonical AMI | Different owner | Deny | Source-image trust boundary. |
| P-03 | `ec2:RunInstances` using approved subnet, SG and key pair | Exact approved resource ARNs | Allow only when all launch resource checks match | Network and key-pair scope. |
| P-04 | Same launch using other subnet/SG/key pair | Non-approved ARN | Deny | Prevent unauthorized builder placement. |
| P-05 | Builder instance launch | `t4g.small` or `t3.small`, required Packer request tags | Allow only when all resource checks match | Instance type and ownership constraints. |
| P-06 | Builder instance launch | Unapproved type or missing required tag | Deny | Prevent unbounded compute or unowned resources. |
| P-07 | Root volume launch | Encrypted gp3, 16 GiB, required Packer tags | Allow only when all resource checks match | Encrypted fixed-size builder volume. |
| P-08 | Root volume launch | Unencrypted, wrong type/size or missing tags | Deny | Storage control. |
| P-09 | `ec2:StopInstances` / `TerminateInstances` | Instance tagged ManagedBy=Packer and Platform=ec2-container-platform | Allow | Builder cleanup. |
| P-10 | Same lifecycle action | Instance without both ownership tags | Deny | Protect unrelated instances. |
| P-11 | `ec2:CreateImage` | Tagged Packer builder instance and required image/snapshot request tags | Allow only when all resource checks match | AMI creation scope. |
| P-12 | `ec2:CreateImage` | Unowned instance | Deny | Prevent imaging unrelated compute. |
| P-13 | `ec2:DeleteVolume`, `DeregisterImage`, `DeleteSnapshot` | Corresponding Packer-owned resource | Allow | Failed-build cleanup. |
| P-14 | Same cleanup actions | Unowned resource | Deny | Cleanup boundary. |

## EC2 runtime role — Terraform-generated policy

| Test | Action and resource | Context | Expected identity-policy result | Purpose |
|---|---|---|---|---|
| R-01 | `ssm:GetParameter(s)` | Approved service runtime parameter ARNs | Allow | Runtime configuration read. |
| R-02 | `ssm:GetParameter(s)` | Parameter outside service path | Deny | Runtime parameter isolation. |
| R-03 | `kms:Decrypt` | Approved CMK, via regional SSM, exact staging/production environment and `runtime/registry-auth` `PARAMETER_ARN` encryption context | Allow only when all conditions match | SecureString decryption boundary for application secrets and Harbor credentials. |
| R-04 | `kms:Decrypt` | Direct KMS call or wrong `kms:ViaService` | Deny | Require SSM-mediated decrypt. |
| R-05 | `kms:Decrypt` | Wrong/missing Parameter Store encryption context | Deny | Restrict decrypt to app environment parameters. |
| R-06 | `kms:Decrypt` | Other KMS key | Deny | Key isolation. |

## Interpretation and evidence to retain

- Record principal ARN, policy version/hash, action, resource ARN, context entries, simulator decision, missing context keys, and timestamp for every case.
- For each expected Deny, confirm that no other attached policy, resource policy, session policy or boundary changes the effective result.
- For each expected Allow, verify the actual service API's dependent actions and resource-level authorization requirements; the simulator does not prove the service request will succeed.
- IAM Policy Simulator support for resource policies and all condition keys varies by action. Where a case cannot be represented faithfully, record it as **not simulated** and use an approved disposable-account integration test instead.
- Use IAM Access Analyzer policy validation on the rendered policies. Resolve errors and review warnings before any attachment.
- Packer remains **NOT ATTACHABLE** until its resource placeholders, Access Analyzer review, successful build and failed-build cleanup tests are complete.
- The deployment role remains blocked until the immutable SSM document and paired caller are reviewed, published and integration-tested.

## Authorization boundary

Preparing this matrix does not authorize AWS API calls. Execution requires explicit approval for the target disposable account, role ARNs, rendered policies and test window. No IAM policy is approved for attachment by this document.
