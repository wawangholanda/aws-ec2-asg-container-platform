variable "parameter_path_prefix" {
  description = "Base SSM path, for example /ec2-container-platform/services/my-service."
  type        = string

  validation {
    condition     = startswith(var.parameter_path_prefix, "/") && !endswith(var.parameter_path_prefix, "/")
    error_message = "parameter_path_prefix must start with / and must not end with /."
  }
}

variable "auto_scaling_group_name" {
  description = "Name of the Auto Scaling Group created by Terraform."
  type        = string
}

variable "launch_template_id" {
  description = "Launch Template ID created by Terraform."
  type        = string
}

variable "launch_template_version" {
  description = "Initial Launch Template version; CI/CD owns the value after bootstrap."
  type        = string
}

variable "ami_id" {
  description = "Initial AMI ID; CI/CD owns the value after bootstrap."
  type        = string
}

variable "instance_type" {
  description = "Initial EC2 instance type; CI/CD owns the value after bootstrap."
  type        = string
}

variable "min_size" {
  description = "Initial ASG minimum capacity managed by Terraform."
  type        = string
}

variable "max_size" {
  description = "Initial ASG maximum capacity managed by Terraform."
  type        = string
}

variable "desired_capacity" {
  description = "Initial ASG desired capacity; CI/CD owns the value after bootstrap."
  type        = string
}

variable "tags" {
  description = "Tags applied to SSM parameters."
  type        = map(string)
  default     = {}
}
