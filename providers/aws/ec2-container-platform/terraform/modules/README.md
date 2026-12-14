# Reusable Terraform modules

This directory contains single-responsibility AWS modules used by the EC2 container platform composition roots and reference examples.

## Modules

| Module | Responsibility |
|---|---|
| `network` | New VPC, public/private subnets, IGW, route tables, optional single NAT Gateway |
| `security-groups` | Public ALB, internal ALB, and application-instance security groups |
| `alb` | Public or internal Application Load Balancer with HTTP redirect and optional ACM HTTPS listener |
| `target-group` | One independently configurable target group |
| `alb-listener-rule` | Host/path conditions and weighted forwarding |
| `alb-fixed-response-rule` | Fixed-response maintenance rules such as HTTP 503 |
| `iam-ec2-role` | EC2 role, SSM managed-instance policy, instance profile, parameter read/decrypt policy |
| `iam-oidc-provider` | One reusable IAM OIDC provider for a publicly reachable issuer |
| `iam-gitlab-oidc-role` | Per-workload GitLab CI role with exact audience and subject trust conditions |
| `ssm-parameters` | Generic Parameter Store parameters, including SecureString |
| `asg-parameters` | Initial ASG metadata parameters with CI/CD ownership handoff for mutable values |
| `asg-termination-draining` | ASG termination lifecycle hook, drain Lambda, scoped IAM, and logging resources |
| `launch-template` | EC2 Launch Template, IMDSv2, encrypted root volume, instance profile |
| `autoscaling-group` | One ASG with configurable target-group attachments; platform composition attaches only the dedicated Health Target Group |

## Composition roots and examples

- `stacks/ec2-container-platform`: reusable existing-VPC production composition root. It requires public and internal ACM certificates, redirects HTTP to HTTPS, requires an explicit service identity and environment host headers, and uses the S3 backend with native S3 lockfile support.
- `examples/existing-vpc`: reference composition that accepts an existing VPC and subnet IDs. ACM certificates are optional for isolated examples; when supplied, HTTPS is enabled and HTTP redirects to HTTPS.
- `examples/new-vpc`: reference composition that creates a new VPC. ACM certificates are optional for isolated examples; when supplied, HTTPS is enabled and HTTP redirects to HTTPS.

The platform topology includes:

- One public and one internal ALB
- Four application target groups (Public/Internal × Blue/Green)
- One dedicated ASG Health Target Group
- One Launch Template and one ASG attached **only** to the dedicated ASG Health Target Group
- Boot reconciliation and deployment logic register instances with the four application target groups
- EC2 IAM role/profile, SSM runtime configuration, atomic deployment state, and ASG operational metadata
- A termination lifecycle hook and drain Lambda for all four application target groups

The ASG must not attach the four application target groups directly. The passive Blue/Green slot must not influence ASG instance health.

## Module consumption

Pin module sources to a reviewed release tag when consuming them:

```hcl
module "network" {
  source = "git::https://github.com/wawangholanda/aws-ec2-asg-container-platform.git//providers/aws/ec2-container-platform/terraform/modules/network?ref=stable-v1.0.0"
}
```

During development, a consumer branch may temporarily reference a feature branch. Do not use a moving branch reference in a production deployment.

## Versioning and validation

Each module has its own README, inputs, outputs, and resource implementation. Before tagging a release, run `terraform fmt -check -recursive`, `terraform init -backend=false`, and `terraform validate` against the stack root and both examples.

The modules do not automatically discover or adopt existing infrastructure. A root configuration must explicitly pass IDs/ARNs for resources it does not create.
