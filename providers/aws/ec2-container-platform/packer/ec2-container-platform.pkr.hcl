packer {
  required_plugins {
    amazon = {
      source  = "github.com/hashicorp/amazon"
      version = "= 1.8.3"
    }
  }
}

variable "aws_region" {
  type = string
}

variable "subnet_id" {
  type = string
}

variable "security_group_id" {
  type = string
}

variable "ssh_keypair_name" {
  type = string
}

variable "ssh_private_key_file" {
  type      = string
  sensitive = true
}

variable "service_name" {
  type    = string
  default = "yourservice"
}

variable "instance_type" {
  type    = string
  default = "t4g.small"
}

variable "architecture" {
  type    = string
  default = "arm64"
}

variable "source_version" {
  type    = string
  default = "unspecified"
}

locals {
  build_timestamp = formatdate("YYYYMMDDhhmmss", timestamp())
  ami_name        = "${var.service_name}-platform-${local.build_timestamp}"
  common_tags = {
    ManagedBy          = "Packer"
    Platform           = "ec2-container-platform"
    Service            = var.service_name
    ApplicationRelease = var.source_version
  }
}

source "amazon-ebs" "platform" {
  region        = var.aws_region
  instance_type = var.instance_type
  subnet_id     = var.subnet_id

  # Reuse pre-created network and SSH resources. The Packer role must not
  # create or mutate security groups or key pairs.
  security_group_id           = var.security_group_id
  ssh_keypair_name            = var.ssh_keypair_name
  ssh_private_key_file        = var.ssh_private_key_file
  associate_public_ip_address = true
  ssh_interface               = "public_ip"
  ssh_username                = "ubuntu"
  ssh_timeout                 = "15m"

  # Enforce IMDSv2 on the temporary builder as well as the final runtime AMI.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  source_ami_filter {
    filters = {
      name                = "ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-${var.architecture == "arm64" ? "arm64" : "amd64"}-server-*"
      architecture        = var.architecture
      root-device-type    = "ebs"
      virtualization-type = "hvm"
    }
    most_recent = true
    owners      = ["099720109477"]
  }

  ami_name              = local.ami_name
  ami_description       = "EC2 Container Platform runtime base for ${var.service_name}; Ubuntu 24.04 ${var.architecture}"
  tags                  = merge(local.common_tags, { Name = local.ami_name })
  snapshot_tags         = merge(local.common_tags, { Name = "${local.ami_name}-root" })
  run_tags              = merge(local.common_tags, { Name = "${local.ami_name}-builder" })
  run_volume_tags       = merge(local.common_tags, { Name = "${local.ami_name}-builder-root" })
  force_deregister      = false
  force_delete_snapshot = false

  launch_block_device_mappings {
    device_name           = "/dev/sda1"
    volume_size           = 16
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }
}

build {
  name    = "ec2-container-platform"
  sources = ["source.amazon-ebs.platform"]

  provisioner "file" {
    source      = "packer/scripts/health_agent.py"
    destination = "/tmp/ecp-health-agent.py"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-health-agent.service"
    destination = "/tmp/ecp-health-agent.service"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-reconcile.sh"
    destination = "/tmp/ecp-reconcile.sh"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-deregister-targets.sh"
    destination = "/tmp/ecp-deregister-targets.sh"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-reconcile.service"
    destination = "/tmp/ecp-reconcile.service"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-deploy.sh"
    destination = "/tmp/ecp-deploy.sh"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-deploy-application.sh"
    destination = "/tmp/ecp-deploy-application.sh"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-deploy-health-sync.sh"
    destination = "/tmp/ecp-deploy-health-sync.sh"
  }

  provisioner "file" {
    source      = "packer/scripts/ecp-deploy-cleanup.sh"
    destination = "/tmp/ecp-deploy-cleanup.sh"
  }

  provisioner "file" {
    source      = "packer/files/docker-compose.yml"
    destination = "/tmp/ecp-deploy-compose.yml"
  }

  provisioner "shell" {
    script           = "packer/scripts/install-runtime.sh"
    environment_vars = ["SERVICE_NAME=${var.service_name}", "AWS_REGION=${var.aws_region}"]
    execute_command  = "chmod +x {{ .Path }}; sudo -E {{ .Path }}"
  }

  post-processor "manifest" {
    output     = "packer/manifest.json"
    strip_path = true
  }
}
