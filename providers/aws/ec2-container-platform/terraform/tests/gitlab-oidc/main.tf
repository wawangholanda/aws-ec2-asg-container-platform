terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "ap-southeast-3"
}

module "gitlab_oidc_provider" {
  source = "../../modules/iam-oidc-provider"

  provider_url   = "https://gitlab-oidc.example.invalid"
  client_id_list = ["sts.amazonaws.com"]
}

module "gitlab_ci_role" {
  source = "../../modules/iam-gitlab-oidc-role"

  role_name    = "example-gitlab-ci"
  provider_url = "https://gitlab-oidc.example.invalid"
  provider_arn = module.gitlab_oidc_provider.arn
  audience     = "sts.amazonaws.com"
  allowed_subjects = [
    "project_path:example/group/project:ref_type:branch:ref:main"
  ]
  tags = {
    Purpose = "Terraform validation fixture only"
  }
}
