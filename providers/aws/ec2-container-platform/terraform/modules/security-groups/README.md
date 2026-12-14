# Security groups module

Creates three security groups in an existing VPC:

- Public ALB: configurable ingress CIDRs and listener ports.
- Internal ALB: configurable approved client CIDRs and listener ports.
- Application instances: application ports allowed only from the two ALB security groups.

The module does not open application ports directly to the internet.

## Outputs

- `public_alb_security_group_id`
- `internal_alb_security_group_id`
- `instance_security_group_id`

## Egress policy

The ALB security groups can egress only to the instance security group on the configured application ports; the internal ALB additionally reaches the dedicated health-agent port. The instance security group has no egress by default. Supply `instance_egress_rules` only for approved destinations, preferably VPC endpoint security groups. This fail-closed default must be configured before an application instance needs outbound access to SSM, a registry, or other dependencies.
