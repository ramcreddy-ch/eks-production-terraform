##############################################################################
# .tflint.hcl
# Author : Ram
# Purpose: TFLint configuration for code quality enforcement
##############################################################################

config {
  call_module_type = "local"
  force            = false
}

plugin "aws" {
  enabled = true
  version = "0.32.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}

# ── Rules ──────────────────────────────────────────────────────────────────
rule "terraform_naming_convention" {
  enabled = true
}

rule "terraform_documented_variables" {
  enabled = true
}

rule "terraform_documented_outputs" {
  enabled = true
}

rule "terraform_required_version" {
  enabled = true
}

rule "terraform_required_providers" {
  enabled = true
}

rule "terraform_unused_declarations" {
  enabled = true
}

rule "aws_instance_invalid_type" {
  enabled = true
}

rule "aws_eks_cluster_invalid_version" {
  enabled = true
}
