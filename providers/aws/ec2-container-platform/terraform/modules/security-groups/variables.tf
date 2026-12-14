variable "name" {
  description = "Name prefix for security groups."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID in which to create the security groups."
  type        = string
}

variable "public_ingress_cidrs" {
  description = "CIDR ranges allowed to reach the public ALB."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "public_ingress_ports" {
  description = "TCP listener ports opened on the public ALB security group."
  type        = list(number)
  default     = [80]
}

variable "internal_ingress_cidrs" {
  description = "CIDR ranges allowed to reach the internal ALB."
  type        = list(string)
}

variable "internal_ingress_ports" {
  description = "TCP listener ports opened on the internal ALB security group."
  type        = list(number)
  default     = [80]
}

variable "app_ports" {
  description = "Application host ports allowed from both ALB security groups."
  type        = list(number)
  default     = [6060, 6061]
}

variable "tags" {
  description = "Tags applied to the security groups."
  type        = map(string)
  default     = {}
}

variable "health_agent_port" {
  description = "Dedicated active-slot readiness agent port, reachable only from the internal ALB security group."
  type        = number
  default     = 9000
  validation {
    condition     = var.health_agent_port >= 1 && var.health_agent_port <= 65535
    error_message = "health_agent_port must be a valid TCP port."
  }
}

variable "instance_egress_rules" {
  description = "Explicit instance egress destinations. Empty by default (deny egress); prefer VPC endpoint security groups over broad internet CIDRs."
  type = list(object({
    description                  = string
    ip_protocol                  = string
    from_port                    = number
    to_port                      = number
    cidr_ipv4                    = optional(string)
    referenced_security_group_id = optional(string)
  }))
  default = []

  validation {
    condition = alltrue([
      for rule in var.instance_egress_rules :
      (rule.cidr_ipv4 != null) != (rule.referenced_security_group_id != null)
    ])
    error_message = "Each instance egress rule must specify exactly one of cidr_ipv4 or referenced_security_group_id."
  }
}
