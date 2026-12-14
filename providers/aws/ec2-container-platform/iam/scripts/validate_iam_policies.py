#!/usr/bin/env python3
"""Offline structural and least-privilege checks for reference IAM JSON policies."""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1] / "policies"
STRICT_POLICIES = {
    "gitlab-runner-asg.json",
    "gitlab-runner-ssm.json",
    "packer-ami-builder.json",
}
READ_ONLY_PREFIXES = (
    "ec2:Describe",
    "autoscaling:Describe",
    "elasticloadbalancing:Describe",
    "ssm:Describe",
    "ssm:GetCommandInvocation",
    "ssm:ListCommandInvocations",
)
errors = []
warnings = []

for policy_path in sorted(ROOT.glob("*.json")):
    try:
        policy = json.loads(policy_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        errors.append(f"{policy_path.name}: invalid JSON: {exc}")
        continue

    if policy.get("Version") != "2012-10-17":
        errors.append(f"{policy_path.name}: missing/unsupported policy Version")

    statements = policy.get("Statement")
    if not isinstance(statements, list) or not statements:
        errors.append(f"{policy_path.name}: Statement must be a non-empty array")
        continue

    for index, statement in enumerate(statements):
        label = f"{policy_path.name} Statement[{index}] ({statement.get('Sid', 'no Sid')})"
        actions = statement.get("Action", [])
        resources = statement.get("Resource", [])
        if isinstance(actions, str):
            actions = [actions]
        if isinstance(resources, str):
            resources = [resources]

        if not actions or not resources:
            errors.append(f"{label}: Action and Resource are required")
            continue

        if any(action == "*" or action.endswith(":*") for action in actions):
            errors.append(f"{label}: wildcard Action is prohibited")

        iam_mutations = [action for action in actions if action.lower().startswith("iam:")]
        if iam_mutations:
            errors.append(
                f"{label}: workload policies must not grant IAM administration or "
                "PassRole permissions: " + ", ".join(iam_mutations)
            )

        if policy_path.name in STRICT_POLICIES and "*" in resources:
            non_read_actions = [
                action for action in actions
                if not action.startswith(READ_ONLY_PREFIXES)
            ]
            if non_read_actions:
                errors.append(
                    f"{label}: Resource '*' used with non-read-only actions: "
                    + ", ".join(non_read_actions)
                )

        for resource in resources:
            if (
                policy_path.name == "packer-ami-builder.json"
                and isinstance(resource, str)
                and resource.endswith("/*")
                and not statement.get("Condition")
            ):
                errors.append(
                    f"{label}: Packer wildcard resource ARN requires an explicit "
                    "resource or request condition"
                )

            if not isinstance(resource, str) or not resource.startswith("arn:aws:"):
                continue
            arn_parts = resource.split(":", 5)
            if len(arn_parts) != 6:
                errors.append(f"{label}: malformed ARN resource: {resource}")
                continue
            service, region, account = arn_parts[2], arn_parts[3], arn_parts[4]
            if region == "*":
                errors.append(f"{label}: wildcard Region is prohibited in scoped ARN: {resource}")
            is_public_aws_resource = (
                service == "ec2"
                and account == ""
                and any(resource_type in resource for resource_type in (":image/", ":snapshot/"))
            )
            is_public_ssm_document = (
                service == "ssm"
                and account == ""
                and ":document/AWS-" in resource
            )
            if account == "*" and not (is_public_aws_resource or is_public_ssm_document):
                errors.append(f"{label}: wildcard account is prohibited in scoped ARN: {resource}")

    if policy_path.name == "packer-ami-builder.json":
        for required_action in (
            "ec2:DeleteVolume",
            "ec2:DeregisterImage",
            "ec2:DeleteSnapshot",
        ):
            matching = [
                statement for statement in statements
                if required_action in (
                    statement.get("Action", [])
                    if isinstance(statement.get("Action", []), list)
                    else [statement.get("Action")]
                )
            ]
            if not matching:
                errors.append(
                    f"{policy_path.name}: missing failure/cleanup permission {required_action}"
                )
                continue
            if not any(
                statement.get("Condition", {}).get("StringEquals", {}).get(
                    "aws:ResourceTag/ManagedBy"
                ) == "Packer"
                and statement.get("Condition", {}).get("StringEquals", {}).get(
                    "aws:ResourceTag/Platform"
                ) == "ec2-container-platform"
                and "*" not in (
                    statement.get("Resource", [])
                    if isinstance(statement.get("Resource", []), list)
                    else [statement.get("Resource")]
                )
                for statement in matching
            ):
                errors.append(
                    f"{policy_path.name}: {required_action} must be restricted to "
                    "Packer-owned tagged resources"
                )

    serialized = json.dumps(policy)
    placeholders = (
        "__AWS_ACCOUNT_ID__",
        "__SSM_PARAMETER_KMS_KEY_ID__",
        "__PACKER_SUBNET_ID__",
        "__PACKER_SECURITY_GROUP_ID__",
        "__PACKER_KEYPAIR_NAME__",
        "__PACKER_VPC_ID__",
        "yourservice",
        "your-platform-name",
        "your-asg-name",
        "your-launch-template-id",
    )
    if any(value in serialized for value in placeholders):
        warnings.append(
            f"{policy_path.name}: contains deliberate deployment placeholders; "
            "render and review exact resource ARNs during AWS integration before attachment"
        )

# Enforce ownership conditions on every Auto Scaling mutation permission.
asg_mutating_actions = {
    "autoscaling:UpdateAutoScalingGroup",
    "autoscaling:StartInstanceRefresh",
    "autoscaling:RollbackInstanceRefresh",
    "autoscaling:PutScalingPolicy",
    "autoscaling:DeletePolicy",
    "autoscaling:PutScheduledUpdateGroupAction",
    "autoscaling:DeleteScheduledAction",
}
for policy_name in ("gitlab-runner-asg.json", "gitlab-runner-ssm.json"):
    policy_path = ROOT / policy_name
    try:
        policy = json.loads(policy_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        errors.append(f"{policy_name}: cannot validate ASG ownership conditions: {exc}")
        continue
    for index, statement in enumerate(policy.get("Statement", [])):
        actions = statement.get("Action", [])
        if isinstance(actions, str):
            actions = [actions]
        protected_actions = asg_mutating_actions.intersection(actions)
        if not protected_actions:
            continue
        condition = statement.get("Condition", {}).get("StringEquals", {})
        if condition.get("autoscaling:ResourceTag/Service") != "yourservice":
            errors.append(
                f"{policy_name} Statement[{index}] ({statement.get('Sid', 'no Sid')}): "
                "all ASG mutation actions require autoscaling:ResourceTag/Service=yourservice"
            )
        resources = statement.get("Resource", [])
        if isinstance(resources, str):
            resources = [resources]
        if not resources or any(
            not isinstance(resource, str)
            or not resource.startswith("arn:aws:autoscaling:ap-southeast-3:")
            or ":autoScalingGroup:" not in resource
            for resource in resources
        ):
            errors.append(
                f"{policy_name} Statement[{index}] ({statement.get('Sid', 'no Sid')}): "
                "ASG mutation actions must remain scoped to Auto Scaling Group ARNs"
            )

# ASG scaling-policy and schedule administration belongs only to the ASG-admin policy.
admin_scaling_actions = {
    "autoscaling:PutScalingPolicy",
    "autoscaling:DeletePolicy",
    "autoscaling:PutScheduledUpdateGroupAction",
    "autoscaling:DeleteScheduledAction",
}
try:
    asg_admin_policy = json.loads((ROOT / "gitlab-runner-asg.json").read_text(encoding="utf-8"))
    app_deploy_policy = json.loads((ROOT / "gitlab-runner-ssm.json").read_text(encoding="utf-8"))
    admin_grants = {
        action
        for statement in asg_admin_policy.get("Statement", [])
        for action in (
            statement.get("Action", [])
            if isinstance(statement.get("Action", []), list)
            else [statement.get("Action")]
        )
    }
    deploy_grants = {
        action
        for statement in app_deploy_policy.get("Statement", [])
        for action in (
            statement.get("Action", [])
            if isinstance(statement.get("Action", []), list)
            else [statement.get("Action")]
        )
    }
    if not admin_scaling_actions.issubset(admin_grants):
        errors.append("gitlab-runner-asg.json must own all scaling-policy and schedule administration actions")
    if admin_scaling_actions.intersection(deploy_grants):
        errors.append("gitlab-runner-ssm.json must not grant ASG scaling-policy or schedule administration")
except (OSError, json.JSONDecodeError) as exc:
    errors.append(f"ASG role separation policies could not be loaded: {exc}")

# The ASG instance-type workflow queries offerings and the health target group.
asg_admin_json = json.loads((ROOT / "gitlab-runner-asg.json").read_text(encoding="utf-8"))
asg_admin_statements = asg_admin_json.get("Statement", [])
if not any(
    "ec2:DescribeInstanceTypeOfferings" in (
        statement.get("Action", [])
        if isinstance(statement.get("Action", []), list)
        else [statement.get("Action")]
    )
    for statement in asg_admin_statements
):
    errors.append("gitlab-runner-asg.json must allow DescribeInstanceTypeOfferings for instance-type validation")
if not any(
    "elasticloadbalancing:DescribeTargetHealth" in (
        statement.get("Action", [])
        if isinstance(statement.get("Action", []), list)
        else [statement.get("Action")]
    )
    and statement.get("Resource") == "*"
    for statement in asg_admin_statements
):
    errors.append(
        "gitlab-runner-asg.json must use Resource '*' for DescribeTargetHealth; "
        "ELBv2 does not support resource-level authorization for this read action"
    )

# Application blue/green deployment may deregister targets only from its four tagged target groups.
ssm_json = json.loads((ROOT / "gitlab-runner-ssm.json").read_text(encoding="utf-8"))
deregister_statements = [
    statement for statement in ssm_json.get("Statement", [])
    if "elasticloadbalancing:DeregisterTargets" in (
        statement.get("Action", [])
        if isinstance(statement.get("Action", []), list)
        else [statement.get("Action")]
    )
]
expected_target_groups = {
    "targetgroup/your-platform-name-pub-blue/",
    "targetgroup/your-platform-name-pub-green/",
    "targetgroup/your-platform-name-int-blue/",
    "targetgroup/your-platform-name-int-green/",
}
if len(deregister_statements) != 1:
    errors.append("gitlab-runner-ssm.json must define exactly one scoped DeregisterTargets statement")
else:
    statement = deregister_statements[0]
    resources = statement.get("Resource", [])
    if isinstance(resources, str):
        resources = [resources]
    if (
        {resource.split(":")[-1].rsplit("/", 1)[0] + "/" for resource in resources}
        != expected_target_groups
        or statement.get("Condition", {}).get("StringEquals", {}).get("aws:ResourceTag/Service") != "yourservice"
    ):
        errors.append("DeregisterTargets must be restricted to the four Service-tagged blue/green target groups")

# ELBv2 listener-rule mutations must also verify the Terraform-owned Service tag.
listener_rule_mutating_actions = {
    "elasticloadbalancing:ModifyRule",
    "elasticloadbalancing:SetRulePriorities",
}
ssm_policy_for_elb = json.loads((ROOT / "gitlab-runner-ssm.json").read_text(encoding="utf-8"))
for index, statement in enumerate(ssm_policy_for_elb.get("Statement", [])):
    actions = statement.get("Action", [])
    if isinstance(actions, str):
        actions = [actions]
    protected_actions = listener_rule_mutating_actions.intersection(actions)
    if not protected_actions:
        continue
    condition = statement.get("Condition", {}).get("StringEquals", {})
    if condition.get("aws:ResourceTag/Service") != "yourservice":
        errors.append(
            f"gitlab-runner-ssm.json Statement[{index}] ({statement.get('Sid', 'no Sid')}): "
            "listener-rule mutation actions require aws:ResourceTag/Service=yourservice"
        )
    resources = statement.get("Resource", [])
    if isinstance(resources, str):
        resources = [resources]
    if not resources or any(
        not isinstance(resource, str)
        or not resource.startswith("arn:aws:elasticloadbalancing:ap-southeast-3:")
        or ":listener-rule/app/" not in resource
        for resource in resources
    ):
        errors.append(
            f"gitlab-runner-ssm.json Statement[{index}] ({statement.get('Sid', 'no Sid')}): "
            "listener-rule mutations must remain scoped to ALB listener-rule ARNs"
        )

# Verify the Terraform source guarantees the same Service tag on the ASG and instances.
stack_main = ROOT.parent.parent / "terraform" / "stacks" / "ec2-container-platform" / "main.tf"
asg_module = ROOT.parent.parent / "terraform" / "modules" / "autoscaling-group" / "main.tf"
launch_template = ROOT.parent.parent / "terraform" / "modules" / "launch-template" / "main.tf"
ec2_iam_role = ROOT.parent.parent / "terraform" / "modules" / "iam-ec2-role" / "main.tf"
ec2_iam_variables = ROOT.parent.parent / "terraform" / "modules" / "iam-ec2-role" / "variables.tf"
try:
    stack_text = stack_main.read_text(encoding="utf-8")
    asg_text = asg_module.read_text(encoding="utf-8")
    launch_text = launch_template.read_text(encoding="utf-8")
    deploy_entrypoint = (ROOT.parent.parent / "packer" / "scripts" / "ecp-deploy.sh").read_text(encoding="utf-8")
    deploy_application = (ROOT.parent.parent / "packer" / "scripts" / "ecp-deploy-application.sh").read_text(encoding="utf-8")
    deploy_cleanup = (ROOT.parent.parent / "packer" / "scripts" / "ecp-deploy-cleanup.sh").read_text(encoding="utf-8")
    deploy_installer = (ROOT.parent.parent / "packer" / "scripts" / "install-runtime.sh").read_text(encoding="utf-8")
    packer_template = (ROOT.parent.parent / "packer" / "ec2-container-platform.pkr.hcl").read_text(encoding="utf-8")
    listener_rule_module = (ROOT.parent.parent / "terraform" / "modules" / "alb-listener-rule" / "main.tf").read_text(encoding="utf-8")
    fixed_rule_module = (ROOT.parent.parent / "terraform" / "modules" / "alb-fixed-response-rule" / "main.tf").read_text(encoding="utf-8")
    ec2_iam_text = ec2_iam_role.read_text(encoding="utf-8")
    ec2_iam_variables_text = ec2_iam_variables.read_text(encoding="utf-8")
    if not all(token in ec2_iam_text for token in (
        '"kms:ViaService" = "ssm.${var.aws_region}.amazonaws.com"',
        '"kms:EncryptionContext:PARAMETER_ARN" = var.kms_parameter_arns',
        'length(var.kms_parameter_arns) > 0',
    )):
        errors.append("EC2 IAM role KMS decrypt must require regional SSM and an explicit parameter encryption-context allowlist")
    if not all(token in ec2_iam_variables_text for token in (
        'variable "kms_parameter_arns"',
        'Exact SSM SecureString parameter ARNs',
        'can(regex("^arn:aws:ssm:[a-z0-9-]+:[0-9]{12}:parameter/[^*?]+$", arn))',
    )):
        errors.append("EC2 IAM role must validate exact non-wildcard KMS parameter ARNs")
    if "ssm_parameter_arns      = [local.app_env_parameter_arn, local.production_app_parameter_arn, local.runtime_config_parameter_arn, local.deployment_state_parameter_arn]" not in stack_text:
        errors.append("Terraform EC2 instance role must include the exact deployment/state parameter ARN for the boot dispatcher")
    if "registry_auth_parameter_arn" not in stack_text or "runtime/registry-auth" not in stack_text:
        errors.append("Terraform EC2 role must include the exact Harbor registry-auth SecureString ARN in its KMS decrypt allowlist")
    if not all(token in stack_text for token in (
        'staging_env_parameter_arn',
        'production_env_parameter_arn',
        'kms_parameter_arns      = [local.staging_env_parameter_arn, local.production_env_parameter_arn, local.registry_auth_parameter_arn]',
        'Service   = var.service_name',
        'tags                      = local.tags',
        'tags                  = local.tags',
        '"image-repository"                = var.image_repository',
    )):
        errors.append("Terraform stack must set Service=var.service_name and pass local.tags to ASG/Launch Template")
    if not all("tags = var.tags" in module_text for module_text in (listener_rule_module, fixed_rule_module)):
        errors.append("Terraform ALB listener-rule modules must apply shared Service tags to listener rules")
    if not all(token in deploy_entrypoint for token in (
        'image-repository',
        'exec /usr/local/lib/ecp-deploy/application.sh',
        'exec /usr/local/lib/ecp-deploy/health-sync.sh',
        'exec /usr/local/lib/ecp-deploy/cleanup.sh',
        'IMAGE_URI',
        'IMAGE_DIGEST=',
        'IMAGE_DIGEST" =~ ^[a-f0-9]{64}$',
    )):
        errors.append("Packer AMI must include a fixed ecp-deploy dispatcher with repository validation and enumerated operations")
    if not all(token in deploy_entrypoint for token in (
        'ENVIRONMENT" == production && "$TARGET_SLOT" == "$ACTIVE_SLOT"',
        'ENVIRONMENT" == production && "$TARGET_SLOT" != "$ACTIVE_SLOT"',
    )):
        errors.append("SSM host dispatcher must restrict Health Agent sync/cleanup to safe production slot states")
    if not all(token in deploy_application for token in (
        '.deployment-version',
        '.deployment-image',
        'Migration image/version must match the deployed candidate slot',
    )):
        errors.append("SSM host migration must match the image digest/version already deployed to the candidate slot")
    if not all(token in deploy_cleanup for token in (
        'describe-target-health',
        'Refusing cleanup: instance',
        'docker rm -f',
    )):
        errors.append("SSM host cleanup must verify target deregistration before removing an inactive slot")
    if not all(token in deploy_installer for token in (
        '/usr/local/sbin/ecp-deploy',
        '/usr/local/lib/ecp-deploy/application.sh',
        '/usr/local/lib/ecp-deploy/health-sync.sh',
        '/usr/local/lib/ecp-deploy/cleanup.sh',
        '/usr/local/share/ecp-deploy/docker-compose.yml',
        'install -m 0750 -o root -g root',
        'dpkg --compare-versions "$SSM_AGENT_VERSION" ge "3.3.2746.0"',
    )):
        errors.append("Packer runtime installer must install the fixed SSM entrypoint and helpers as root-owned files")
    if not all(token in packer_template for token in (
        'packer/scripts/ecp-deploy.sh',
        'packer/scripts/ecp-deploy-application.sh',
        'packer/scripts/ecp-deploy-health-sync.sh',
        'packer/scripts/ecp-deploy-cleanup.sh',
        'packer/files/docker-compose.yml',
    )):
        errors.append("Packer template must upload every fixed SSM deployment helper and the trusted Compose file")
    if "propagate_at_launch = true" not in asg_text:
        errors.append("Terraform ASG module must propagate tags to launched EC2 instances")
    if not all(token in launch_text for token in (
        'resource_type = "instance"',
        'tags          = merge(var.tags, { Name = var.instance_name_tag })',
    )):
        errors.append("Terraform Launch Template must apply Service tags directly to EC2 instances")
except OSError as exc:
    errors.append(f"Terraform Service-tag contract could not be loaded: {exc}")

# The SSM deployment role must never regain the AWS-owned arbitrary-shell document.
ssm_policy_path = ROOT / "gitlab-runner-ssm.json"
ssm_document_path = ROOT.parent.parent / "ssm-documents" / "EC2ContainerPlatform-Deploy-v1.json"
try:
    ssm_policy = json.loads(ssm_policy_path.read_text(encoding="utf-8"))
    ssm_document = json.loads(ssm_document_path.read_text(encoding="utf-8"))
    deployment_state_arn = (
        "arn:aws:ssm:ap-southeast-3:__AWS_ACCOUNT_ID__:"
        "parameter/ec2-container-platform/services/yourservice/deployment/state"
    )
    instance_parameter_policy = json.loads(
        (ROOT / "ec2-parameter-store-read.json").read_text(encoding="utf-8")
    )
    instance_state_statements = [
        statement for statement in instance_parameter_policy.get("Statement", [])
        if "ssm:GetParameter" in (
            statement.get("Action", [])
            if isinstance(statement.get("Action", []), list)
            else [statement.get("Action")]
        )
        and deployment_state_arn in (
            statement.get("Resource", [])
            if isinstance(statement.get("Resource", []), list)
            else [statement.get("Resource")]
        )
    ]
    if len(instance_state_statements) != 1:
        errors.append(
            "ec2-parameter-store-read.json: EC2 runtime role must read the exact deployment/state parameter"
        )
    registry_auth_arn = (
        "arn:aws:ssm:ap-southeast-3:__AWS_ACCOUNT_ID__:"
        "parameter/ec2-container-platform/services/yourservice/runtime/registry-auth"
    )
    registry_kms_statements = [
        statement for statement in instance_parameter_policy.get("Statement", [])
        if "kms:Decrypt" in (
            statement.get("Action", [])
            if isinstance(statement.get("Action", []), list)
            else [statement.get("Action")]
        )
        and registry_auth_arn in statement.get("Condition", {}).get("StringLike", {}).get(
            "kms:EncryptionContext:PARAMETER_ARN", []
        )
        and statement.get("Condition", {}).get("StringEquals", {}).get(
            "kms:ViaService"
        ) == "ssm.ap-southeast-3.amazonaws.com"
    ]
    if len(registry_kms_statements) != 1:
        errors.append(
            "ec2-parameter-store-read.json: Harbor registry-auth decrypt must be scoped to its exact ARN and regional SSM ViaService"
        )
    for action, expected_sid in (
        ("ssm:GetParameter", "ReadPlatformDeploymentState"),
        ("ssm:PutParameter", "UpdatePlatformDeploymentState"),
    ):
        state_statements = [
            statement for statement in ssm_policy.get("Statement", [])
            if action in (
                statement.get("Action", [])
                if isinstance(statement.get("Action", []), list)
                else [statement.get("Action")]
            )
            and deployment_state_arn in (
                statement.get("Resource", [])
                if isinstance(statement.get("Resource", []), list)
                else [statement.get("Resource")]
            )
        ]
        if len(state_statements) != 1 or state_statements[0].get("Sid") != expected_sid:
            errors.append(
                f"gitlab-runner-ssm.json: {action} must be granted exactly once "
                f"on the deployment/state parameter under {expected_sid}"
            )
    send_command_statements = [
        statement for statement in ssm_policy.get("Statement", [])
        if "ssm:SendCommand" in (
            statement.get("Action", [])
            if isinstance(statement.get("Action", []), list)
            else [statement.get("Action")]
        )
    ]
    expected_document_arn = (
        "arn:aws:ssm:ap-southeast-3:__AWS_ACCOUNT_ID__:"
        "document/EC2ContainerPlatform-Deploy-v1"
    )
    document_resources = [
        resource
        for statement in send_command_statements
        for resource in (
            statement.get("Resource", [])
            if isinstance(statement.get("Resource", []), list)
            else [statement.get("Resource")]
        )
        if isinstance(resource, str) and ":document/" in resource
    ]
    if any(":document/AWS-RunShellScript" in resource for resource in document_resources):
        errors.append("gitlab-runner-ssm.json: AWS-RunShellScript is prohibited")
    if document_resources != [expected_document_arn]:
        errors.append(
            "gitlab-runner-ssm.json: document resources for SendCommand must be "
            "exactly the account-owned EC2ContainerPlatform-Deploy-v1 ARN; "
            "additional or wildcard document permissions are prohibited"
        )
    if ssm_document.get("schemaVersion") != "2.2":
        errors.append("EC2ContainerPlatform-Deploy-v1.json: schemaVersion must be 2.2")
    parameters = ssm_document.get("parameters", {})
    required_parameters = {"Environment", "Operation", "ImageUri", "Version", "TargetSlot"}
    if set(parameters) != required_parameters:
        errors.append(
            "EC2ContainerPlatform-Deploy-v1.json: parameters must be exactly "
            "Environment, Operation, ImageUri, Version, and TargetSlot"
        )
    for parameter_name, parameter in parameters.items():
        if parameter.get("interpolationType") != "ENV_VAR":
            errors.append(
                f"EC2ContainerPlatform-Deploy-v1.json: {parameter_name} must use ENV_VAR interpolation"
            )
    if parameters.get("Environment", {}).get("allowedValues") != ["staging", "production"]:
        errors.append("EC2ContainerPlatform-Deploy-v1.json: Environment must allow only staging/production")
    if parameters.get("Operation", {}).get("allowedValues") != ["deploy", "migrate", "health-sync", "cleanup"]:
        errors.append("EC2ContainerPlatform-Deploy-v1.json: Operation must allow only fixed deploy/migrate/health-sync/cleanup operations")
    if parameters.get("TargetSlot", {}).get("allowedValues") != ["blue", "green"]:
        errors.append("EC2ContainerPlatform-Deploy-v1.json: TargetSlot must allow only blue/green")
    if parameters.get("ImageUri", {}).get("allowedPattern") != "^[A-Za-z0-9][A-Za-z0-9._:/@-]{0,254}$":
        errors.append("EC2ContainerPlatform-Deploy-v1.json: ImageUri must use the reviewed URI character allowlist")
    if parameters.get("Version", {}).get("allowedPattern") != "^[A-Za-z0-9][A-Za-z0-9._+-]{0,127}$":
        errors.append("EC2ContainerPlatform-Deploy-v1.json: Version must use the reviewed release identifier allowlist")
    run_commands = [
        command
        for step in ssm_document.get("mainSteps", [])
        for command in step.get("inputs", {}).get("runCommand", [])
    ]
    if run_commands != ["set -eu", "test -x /usr/local/sbin/ecp-deploy", "exec /usr/local/sbin/ecp-deploy"]:
        errors.append("EC2ContainerPlatform-Deploy-v1.json: runCommand must invoke only the fixed ecp-deploy entrypoint")
    if any("{{" in command or "}}" in command for command in run_commands):
        errors.append("EC2ContainerPlatform-Deploy-v1.json: raw SSM parameter substitution is prohibited")
except (OSError, json.JSONDecodeError) as exc:
    errors.append(f"SSM deployment document/policy contract could not be loaded: {exc}")

for warning in warnings:
    print(f"WARNING: {warning}")

if errors:
    for error in errors:
        print(f"ERROR: {error}")
    sys.exit(1)

print(f"Validated {len(list(ROOT.glob('*.json')))} IAM JSON policy files.")
