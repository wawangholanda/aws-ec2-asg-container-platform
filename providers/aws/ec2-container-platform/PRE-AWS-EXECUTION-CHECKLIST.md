# EC2 Container Platform — pre-AWS execution checklist

## Purpose and hard boundary

This checklist defines a controlled sequence for moving from offline validation to an explicitly authorized AWS test. It is an operator runbook, not authorization to use AWS.

## Gate 0 — repository and source review

- [ ] Review the exact Git commit and pinned reusable-template ref.
- [ ] Run Terraform formatting and validation for every root used by the intended deployment mode.
- [ ] Run all AWS-mocked shell regression tests.
- [ ] Run GitLab CI Lint against the merged consuming-project pipeline.
- [ ] Scan the complete repository and CI variables for credentials, account-specific identifiers, customer domains, private CIDRs and project-specific strings.
- [ ] Confirm that the consuming application owns its tests, service name, container build context and application configuration.

## Gate 1 — owner inputs and deployment scope (no AWS changes)

- [ ] Confirm the target AWS account and region with the owner.
- [ ] Confirm whether the work is an isolated new-VPC validation or a customer existing-VPC implementation.
- [ ] Define the service name, environment names, availability objectives, expected capacity, architecture and cost budget.
- [ ] Confirm Public and Internal traffic requirements and the four application Target Group ARNs.
- [ ] Confirm the dedicated Health Target Group, listener-rule ARNs, health endpoint and expected readiness behavior.
- [ ] Confirm registry location, image retention, DNS/TLS/WAF responsibilities and secret-management requirements.
- [ ] Define a cleanup plan and a change window.

## Gate 2 — identity and IAM

- [ ] Configure GitLab OIDC federation for the exact project and protected refs.
- [ ] Review the role trust policy and permissions against the deployment actions actually used.
- [ ] Run IAM policy validation and Access Analyzer review where applicable.
- [ ] Confirm the deployment role cannot modify IAM, SSM documents or unrelated customer resources unless separately required and approved.
- [ ] Confirm no long-lived AWS access keys are stored in GitLab variables.

## Gate 3 — network and Terraform plan

- [ ] For isolated testing, use the new-VPC example with a dedicated disposable state, explicit CIDR plan, budget and cleanup procedure.
- [ ] For customer deployment, use the existing-VPC example with customer-supplied identifiers; keep customer VPC, subnets, route tables and gateways externally owned unless separately approved.
- [ ] Prepare untracked backend and tfvars inputs; never commit state, plan files, credentials or real tfvars.
- [ ] Verify subnet/AZ coverage, routing, security-group boundaries, endpoint strategy, logging and egress.
- [ ] Review the exact Terraform plan for resource counts, replacements, destruction, public exposure, IAM changes and recurring cost.
- [ ] Do not apply until the owner approves the exact plan.

## Gate 4 — runtime AMI and host contract

- [ ] Review Packer source, plugin versions, checksum verification and builder network restrictions.
- [ ] Confirm the builder IAM role and temporary resources are least-privilege and cleaned up on success, failure and cancellation.
- [ ] Build the runtime AMI only in the approved test account.
- [ ] Verify architecture, HVM/EBS root device, SSM Agent, Health Agent, deployment dispatcher and root-owned helper permissions.
- [ ] Test boot reconciliation and readiness behavior before enabling ASG Instance Refresh.

## Gate 5 — SSM deployment contract

- [ ] Publish the reviewed, versioned SSM document only through a separately authorized administrative role.
- [ ] Confirm the deployment role is scoped to the exact document and service-tagged instances.
- [ ] Test deploy, migration, health-sync and cleanup operations, invalid parameters, image digest validation, rollback and target deregistration/draining.
- [ ] Keep application secrets out of command text, logs and artifacts.

## Gate 6 — GitLab project and CI configuration

- [ ] Pin the remote include URL and `PLATFORM_TEMPLATE_REF` to the same reviewed release tag.
- [ ] Configure protected/masked variables and the intended runner tag.
- [ ] Verify registry authentication and immutable image digest propagation.
- [ ] Keep `ENABLE_AWS_DEPLOYMENT=false`, `AWS_DEPLOYMENT_APPROVAL` empty, `ASG_BOOTSTRAP_RECONCILIATION_READY=false` and `ASG_SCALE_IN_DRAINING_READY=false` during offline validation.
- [ ] Verify the pipeline's non-deployment/admin preview path before enabling AWS actions.

## Gate 7 — authorized staging canary (not production)

Only after Gates 0–6 are reviewed and the owner explicitly authorizes the account, resources, budget and change window:

- [ ] Apply only the approved staging/test Terraform plan.
- [ ] Verify GitLab OIDC role assumption and CloudTrail identity/session evidence.
- [ ] Verify SSM connectivity and publish the approved SSM document version.
- [ ] Build the runtime AMI and verify the EC2 instance boots and registers correctly.
- [ ] Verify Health Agent readiness and dedicated ASG Health Target Group behavior.
- [ ] Exercise replacement and confirm the ASG does not mark an instance healthy before application readiness.
- [ ] Test all four application Target Groups and coordinated Public/Internal listener promotion.
- [ ] Test rollback, target draining, termination lifecycle hooks, capacity changes and failure handling.
- [ ] Record sanitized logs, screenshots, costs and unresolved exceptions.

## Gate 8 — separate production authorization

- [ ] Review staging evidence and close critical/high findings.
- [ ] Confirm production DNS/TLS/WAF, KMS, logging, backups, egress, capacity, budget and rollback.
- [ ] Obtain separate production authorization and an approved change window.
- [ ] Set only the exact deployment approval and readiness flags required for the approved operation.

## Required safe defaults

| Variable | Required default |
|---|---|
| `ENABLE_AWS_DEPLOYMENT` | `false` |
| `AWS_DEPLOYMENT_APPROVAL` | empty/unset |
| `ASG_BOOTSTRAP_RECONCILIATION_READY` | `false` |
| `ASG_SCALE_IN_DRAINING_READY` | `false` |
| `RUN_DATABASE_MIGRATIONS` | `false` |

## Completion definition

Offline preparation is complete only when the repository baseline is green, the consumer contract is reviewed, the Terraform plan is understood, and live-test gates are documented. This is not proof of AWS or production readiness. IAM/OIDC behavior, AMI boot, SSM execution, target health, ASG lifecycle behavior, listener switching, rollback and production safety require authorized live tests.
