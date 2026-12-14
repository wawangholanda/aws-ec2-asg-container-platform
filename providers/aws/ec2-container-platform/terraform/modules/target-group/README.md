# Target group module

Creates one target group. Call it four times for the platform architecture:

- Public Blue
- Public Green
- Internal Blue
- Internal Green

Target groups remain separate resources even though they register the same EC2 instances through one Auto Scaling Group.

## Outputs

- `arn`
- `arn_suffix`
- `name`
