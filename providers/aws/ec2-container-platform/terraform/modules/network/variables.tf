variable "name" {
  description = "Name prefix used for network resources."
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9-]{1,32}$", var.name))
    error_message = "name must be 1-32 characters and contain only letters, numbers, and hyphens."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR block for the VPC."
  type        = string
  default     = "10.40.0.0/16"

  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "vpc_cidr must be a valid IPv4 CIDR block."
  }
}

variable "availability_zones" {
  description = "Explicit Availability Zone names, pinned for deterministic subnet placement."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) >= 2 && length(var.availability_zones) <= 3 && length(distinct(var.availability_zones)) == length(var.availability_zones)
    error_message = "Provide two or three unique, explicitly approved Availability Zone names."
  }
}

variable "public_subnet_cidrs" {
  description = "One public subnet CIDR per selected Availability Zone."
  type        = list(string)
  default     = ["10.40.1.0/24", "10.40.2.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) == length(var.availability_zones) && length(distinct(var.public_subnet_cidrs)) == length(var.public_subnet_cidrs) && alltrue([for cidr in var.public_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Provide one unique, valid IPv4 public subnet CIDR for each selected Availability Zone."
  }
}

variable "private_subnet_cidrs" {
  description = "One private subnet CIDR per selected Availability Zone."
  type        = list(string)
  default     = ["10.40.11.0/24", "10.40.12.0/24"]

  validation {
    condition     = length(var.private_subnet_cidrs) == length(var.availability_zones) && length(distinct(var.private_subnet_cidrs)) == length(var.private_subnet_cidrs) && alltrue([for cidr in var.private_subnet_cidrs : can(cidrhost(cidr, 0))])
    error_message = "Provide one unique, valid IPv4 private subnet CIDR for each selected Availability Zone."
  }
}

variable "enable_nat_gateway" {
  description = "Create one NAT Gateway in the first public subnet for private-subnet egress."
  type        = bool
  default     = true
}

variable "tags" {
  description = "Tags applied to all resources created by this module."
  type        = map(string)
  default     = {}
}

variable "flow_logs_kms_key_arn" {
  description = "Customer-managed KMS key ARN for encrypting VPC Flow Logs in CloudWatch Logs."
  type        = string
}
