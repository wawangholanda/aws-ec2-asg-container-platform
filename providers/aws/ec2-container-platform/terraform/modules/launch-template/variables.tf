variable "name" {
  description = "Launch Template name prefix."
  type        = string
}

variable "ami_id" {
  description = "AMI ID for the EC2 instances."
  type        = string
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.micro"
}

variable "instance_profile_name" {
  description = "IAM instance profile name."
  type        = string
}

variable "security_group_ids" {
  description = "Security group IDs attached to instances."
  type        = list(string)
}

variable "user_data" {
  description = "Optional raw user-data script; the module base64-encodes it."
  type        = string
  default     = ""
}

variable "instance_name_tag" {
  description = "Name tag propagated to EC2 instances."
  type        = string
}

variable "root_device_name" {
  description = "AMI root device name."
  type        = string
  default     = "/dev/xvda"
}

variable "root_volume_size" {
  description = "Root EBS volume size in GiB."
  type        = number
  default     = 12
}

variable "root_volume_type" {
  description = "Root EBS volume type."
  type        = string
  default     = "gp3"
}

variable "metadata_http_put_response_hop_limit" {
  description = "IMDSv2 response hop limit. Keep at 1; workloads in containers must use workload-specific credentials instead of host instance credentials."
  type        = number
  default     = 1

  validation {
    condition     = var.metadata_http_put_response_hop_limit == 1
    error_message = "The platform baseline requires an IMDSv2 response hop limit of 1."
  }
}

variable "tags" {
  description = "Tags applied to the launch template and EBS volumes."
  type        = map(string)
  default     = {}
}
