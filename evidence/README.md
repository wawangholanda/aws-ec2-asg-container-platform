# Evidence

This directory stores copies of genuine validation outputs and sanitized screenshots for the public portfolio repository.

Do not add placeholder screenshots or evidence for tests that have not been run. The current project has not been deployed to AWS, so this directory must not imply that AWS infrastructure, Auto Scaling, ALB switching, application deployment, or production rollback has been tested.

## Directories

- `terraform/`: output from Terraform formatting, initialization, and validation.
- `routing/`: output from valid and invalid Blue/Green input tests.
- `pipeline/`: screenshots and job logs from actual GitLab pipeline runs.
- `screenshots/`: selected sanitized visuals copied for portfolio and LinkedIn use.

Keep raw evidence in the repository and use copies of selected screenshots in LinkedIn posts. Remove credentials, account identifiers, customer information, and sensitive network details before publishing.
