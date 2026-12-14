# ALB listener rule module

Creates one listener rule with weighted forwarding to one or more target groups and optional host-header/path-pattern conditions.

Use separate calls for public staging, public production, and internal production rules. Each ALB has its own listener and rules; target groups must be associated with the corresponding ALB.

## Outputs

- `arn`
- `priority`
