# Network module

Creates a new VPC with public and private subnets across two or three Availability Zones.

## Resources

- VPC with DNS support and hostnames enabled
- Internet Gateway
- Public and private subnets
- Public and private route tables and associations
- Optional single NAT Gateway in the first public subnet

A single NAT Gateway keeps the example cost lower but is not highly available. If NAT is disabled, private workloads need another egress path (for example, the required VPC endpoints).

## Example

```hcl
module "network" {
  source = "git::https://github.com/wawangholanda/ec2-container-platform.git//terraform/modules/network?ref=v1.0.0"

  name                = "example-platform"
  vpc_cidr            = "10.40.0.0/16"
  public_subnet_cidrs = ["10.40.1.0/24", "10.40.2.0/24"]
  private_subnet_cidrs = ["10.40.11.0/24", "10.40.12.0/24"]
  enable_nat_gateway  = true

  tags = {
    Project     = "example-platform"
    Environment = "test"
    ManagedBy   = "Terraform"
  }
}
```

## Outputs

- `vpc_id`
- `vpc_cidr_block`
- `public_subnet_ids`
- `private_subnet_ids`
- `public_subnet_ids_by_az`
- `private_subnet_ids_by_az`
- `nat_gateway_id`
