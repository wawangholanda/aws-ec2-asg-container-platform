# Source map and update process

This repository is the versioned distribution of reusable platform assets. GitHub visibility is currently private; external consumers cannot fetch the raw include or clone the repository anonymously until it is made public or an accessible mirror is published. The organization repositories remain the engineering source of truth; this repository vendors a reviewed snapshot so application projects can consume one stable public ref.

| Public distribution path | Maintained source | Notes |
|---|---|---|
| `templates/gitlab/ec2-container-platform.yml` | `platform-cicd/templates/gitlab/ec2-container-platform.yml` | Adapted to clone this public repository at `PLATFORM_TEMPLATE_REF`; no private sibling repository access is required by consumers. |
| `templates/aws-ec2-container-platform/` | `platform-cicd/templates/aws-ec2-container-platform/` | Shared deployment, routing, scaling and remote SSM scripts. |
| `providers/aws/ec2-container-platform/terraform/` | `platform-infrastructure/providers/aws/ec2-container-platform/terraform/` | Modules, new/existing VPC examples and composed stack. |
| `providers/aws/ec2-container-platform/packer/` | `platform-infrastructure/providers/aws/ec2-container-platform/packer/` | Runtime AMI, health agent, deployment and reconciliation services. |
| `providers/aws/ec2-container-platform/iam/` | `platform-infrastructure/providers/aws/ec2-container-platform/iam/` | IAM policies, OIDC and policy validation assets. |
| `providers/aws/ec2-container-platform/ssm-documents/` | `platform-infrastructure/providers/aws/ec2-container-platform/ssm-documents/` | Restricted SSM deployment document. |
| `tests/aws-ec2-container-platform/` | `platform-validation/suites/aws-ec2-container-platform/` | Mock suites adapted to validate the vendored files and generic approval contract. |

## Refresh process

1. Review changes in the maintained organization repositories.
2. Copy only generic, reviewed assets. Exclude customer names, account IDs, ARNs, domains, private CIDRs, credentials and project-specific approvals.
3. Update the vendored GitLab template and its tests together.
4. Run the root GitLab validation pipeline and the local commands in the README.
5. Inspect the complete diff and scan for customer/project identifiers.
6. Publish a reviewed `stable-vX.Y.Z` tag only after the consumer contract is tested.

Do not make this repository depend on private organization repositories at runtime. Consumers should only need the public distribution ref and their own environment configuration.

## Current provenance boundary

The pipeline template is adapted from the latest organization template. The scripts, Terraform, Packer, IAM and validation files are vendored snapshots. Updating the organization source repositories does not automatically update this public distribution; refresh and review are deliberate release steps.
