##############################################################################
# versions.tf
# Author : Ram
# Purpose: Provider and Terraform version constraints for Production EKS
##############################################################################

terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.40"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.27"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.13"
    }
    kubectl = {
      source  = "gavinbunney/kubectl"
      version = "~> 1.14"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "~> 4.0"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.11"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.2"
    }
  }

  # ---------------------------------------------------------------------------
  # Remote State — S3 backend with DynamoDB locking
  # Uncomment and fill in for real usage
  # ---------------------------------------------------------------------------
  # backend "s3" {
  #   bucket         = "ram-terraform-state-<account-id>"
  #   key            = "eks/production/terraform.tfstate"
  #   region         = "us-east-1"
  #   encrypt        = true
  #   kms_key_id     = "arn:aws:kms:us-east-1:<account-id>:key/<kms-key-id>"
  #   dynamodb_table = "terraform-state-lock"
  # }
}
