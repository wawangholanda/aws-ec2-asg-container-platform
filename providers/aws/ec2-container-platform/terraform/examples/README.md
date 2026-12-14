# Terraform examples

These examples show how to compose the reusable modules in [`terraform/modules`](../modules/README.md).

| Example | Network ownership | Use it when |
|---|---|---|
| [`new-vpc/`](new-vpc/README.md) | Terraform creates the VPC, subnets, gateways, and route tables | Mandatory isolated network for proposal/testing |
| [`existing-vpc/`](existing-vpc/README.md) | Customer retains network ownership; Terraform reads supplied VPC/subnet inputs | Customer production or any environment with an established network |

The ownership contract is documented in [`../NETWORK_OWNERSHIP.md`](../NETWORK_OWNERSHIP.md). The two modes are separate composition roots, each declares an S3 backend, and must use separate S3 backend keys and independent state histories. Both include an untracked `backend.hcl.example` contract; CI validation uses `-backend=false` and does not access AWS. Never copy a test state into production or import customer shared networking into the platform state.

Both examples build the EC2 container platform layer: security groups, public/internal ALBs, Blue/Green target groups and listener rules, runtime SSM parameters, an EC2 IAM role, a Launch Template, and an Auto Scaling Group. The ASG instance type and minimum capacity are read from separate, pre-created SSM parameters; maximum capacity remains Terraform-managed. The ASG module ignores subsequent desired-capacity changes so normal Terraform applies do not reset live Auto Scaling activity.

## Important

- These are composition examples, not production-ready deployments.
- The new-VPC example is the isolated proposal/test path; the existing-VPC path is the customer production model.
- Import is allowed only for dedicated platform resources after explicit customer approval and ownership/state reconciliation. Do not import the customer's VPC or shared network resources.
- Review every variable and the Terraform plan before applying.
- Use placeholder values only in example tfvars. Never commit secrets or Terraform state.
- The examples use local module paths because they live in the same repository. External consumers should use a pinned Git ref or release tag.
- The examples do not deploy an application image. Provide an AMI/user-data bootstrap that installs the required runtime and configures the application deployment process.
