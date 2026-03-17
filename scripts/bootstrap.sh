#!/usr/bin/env bash
##############################################################################
# scripts/bootstrap.sh
# Author : Ram
# Purpose: One-time bootstrap — create S3 backend bucket, DynamoDB lock
#          table, and OIDC role for GitHub Actions before first `terraform init`
##############################################################################
set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
BUCKET_NAME="ram-terraform-state-${ACCOUNT_ID}"
DYNAMO_TABLE="terraform-state-lock"
GITHUB_ORG="${GITHUB_ORG:-your-github-org}"
GITHUB_REPO="${GITHUB_REPO:-eks-production-terraform}"

echo "==> Bootstrapping Terraform remote state for account ${ACCOUNT_ID}"

# ── S3 State Bucket ────────────────────────────────────────────────────────
aws s3api create-bucket \
  --bucket "${BUCKET_NAME}" \
  --region "${AWS_REGION}" \
  $([ "${AWS_REGION}" != "us-east-1" ] && echo "--create-bucket-configuration LocationConstraint=${AWS_REGION}") \
  || echo "Bucket already exists"

aws s3api put-bucket-versioning \
  --bucket "${BUCKET_NAME}" \
  --versioning-configuration Status=Enabled

aws s3api put-bucket-encryption \
  --bucket "${BUCKET_NAME}" \
  --server-side-encryption-configuration '{
    "Rules": [{
      "ApplyServerSideEncryptionByDefault": {
        "SSEAlgorithm": "aws:kms"
      },
      "BucketKeyEnabled": true
    }]
  }'

aws s3api put-public-access-block \
  --bucket "${BUCKET_NAME}" \
  --public-access-block-configuration \
    "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

echo "✅  S3 backend bucket: ${BUCKET_NAME}"

# ── DynamoDB Lock Table ────────────────────────────────────────────────────
aws dynamodb create-table \
  --table-name "${DYNAMO_TABLE}" \
  --attribute-definitions AttributeName=LockID,AttributeType=S \
  --key-schema AttributeName=LockID,KeyType=HASH \
  --billing-mode PAY_PER_REQUEST \
  --region "${AWS_REGION}" \
  || echo "DynamoDB table already exists"

echo "✅  DynamoDB lock table: ${DYNAMO_TABLE}"

# ── IAM OIDC Role for GitHub Actions ──────────────────────────────────────
OIDC_PROVIDER_URL="token.actions.githubusercontent.com"

# Check/create OIDC provider
aws iam create-open-id-connect-provider \
  --url "https://${OIDC_PROVIDER_URL}" \
  --client-id-list "sts.amazonaws.com" \
  --thumbprint-list "6938fd4d98bab03faadb97b34396831e3780aea1" \
  2>/dev/null || echo "OIDC provider already exists"

TRUST_POLICY=$(cat <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": {
      "Federated": "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/${OIDC_PROVIDER_URL}"
    },
    "Action": "sts:AssumeRoleWithWebIdentity",
    "Condition": {
      "StringEquals": {
        "${OIDC_PROVIDER_URL}:aud": "sts.amazonaws.com"
      },
      "StringLike": {
        "${OIDC_PROVIDER_URL}:sub": "repo:${GITHUB_ORG}/${GITHUB_REPO}:*"
      }
    }
  }]
}
EOF
)

ROLE_NAME="GitHubActions-TerraformRole"
aws iam create-role \
  --role-name "${ROLE_NAME}" \
  --assume-role-policy-document "${TRUST_POLICY}" \
  --description "GitHub Actions role for EKS Terraform deployments — Ram" \
  2>/dev/null || echo "IAM role already exists"

aws iam attach-role-policy \
  --role-name "${ROLE_NAME}" \
  --policy-arn "arn:aws:iam::aws:policy/AdministratorAccess" \
  || echo "Policy already attached"

ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${ROLE_NAME}"
echo "✅  GitHub Actions IAM role: ${ROLE_ARN}"

# ── Print next steps ───────────────────────────────────────────────────────
cat <<INSTRUCTIONS

============================================================
  Bootstrap complete — next steps
============================================================

1. Uncomment the backend block in versions.tf and set:
   bucket  = "${BUCKET_NAME}"
   region  = "${AWS_REGION}"

2. Add these GitHub Actions secrets to your repo:
   AWS_ROLE_ARN         = ${ROLE_ARN}
   SLACK_WEBHOOK_URL    = <your-slack-webhook>
   INFRACOST_API_KEY    = <your-infracost-key>

3. Run:
   terraform init
   terraform plan -var-file=environments/prod/terraform.tfvars
   terraform apply -var-file=environments/prod/terraform.tfvars

============================================================
INSTRUCTIONS
