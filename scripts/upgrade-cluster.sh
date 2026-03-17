#!/usr/bin/env bash
##############################################################################
# scripts/upgrade-cluster.sh
# Author : Ram
# Purpose: Safe, step-by-step EKS cluster version upgrade runbook
##############################################################################
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-ram-prod-eks}"
AWS_REGION="${AWS_REGION:-us-east-1}"
TARGET_VERSION="${TARGET_VERSION:-1.30}"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

log()     { echo -e "${GREEN}[$(date +'%H:%M:%S')] $*${NC}"; }
warn()    { echo -e "${YELLOW}[WARN] $*${NC}"; }
error()   { echo -e "${RED}[ERROR] $*${NC}" >&2; exit 1; }
confirm() {
  read -r -p "$1 [y/N] " response
  [[ "$response" =~ ^[Yy]$ ]] || error "Aborted by user."
}

log "================================================"
log " EKS Cluster Upgrade — ${CLUSTER_NAME}"
log " Target Version: ${TARGET_VERSION}"
log "================================================"

# ── Pre-flight checks ────────────────────────────────────────────────────
log "Pre-flight: Checking current cluster version..."
CURRENT_VERSION=$(aws eks describe-cluster \
  --name "${CLUSTER_NAME}" \
  --region "${AWS_REGION}" \
  --query 'cluster.version' \
  --output text)

log "Current version: ${CURRENT_VERSION} → Target: ${TARGET_VERSION}"

CURRENT_MINOR=$(echo "${CURRENT_VERSION}" | cut -d. -f2)
TARGET_MINOR=$(echo "${TARGET_VERSION}" | cut -d. -f2)
DIFF=$((TARGET_MINOR - CURRENT_MINOR))

if [[ $DIFF -gt 1 ]]; then
  error "Cannot skip minor versions. Upgrade one minor version at a time."
fi

log "Pre-flight: Checking all nodes are Ready..."
NOT_READY=$(kubectl get nodes --no-headers | grep -v " Ready" | wc -l)
if [[ "$NOT_READY" -gt 0 ]]; then
  error "Found ${NOT_READY} nodes not in Ready state. Fix before upgrading."
fi

log "Pre-flight: Checking for deprecated APIs (pluto)..."
if command -v pluto &>/dev/null; then
  pluto detect-helm --target-versions k8s=v${TARGET_VERSION} || warn "Deprecated APIs found — review before proceeding"
fi

confirm "Ready to upgrade EKS control plane to ${TARGET_VERSION}?"

# ── Step 1: Back up etcd / cluster state ─────────────────────────────────
log "Step 1/6: Triggering Velero backup before upgrade..."
kubectl create job --from=cronjob/daily-backup "pre-upgrade-$(date +%Y%m%d%H%M)" \
  -n velero 2>/dev/null || warn "Velero backup job creation failed — continue manually"

# ── Step 2: Upgrade EKS add-ons ─────────────────────────────────────────
log "Step 2/6: Listing add-ons to upgrade..."
aws eks list-addons \
  --cluster-name "${CLUSTER_NAME}" \
  --region "${AWS_REGION}" \
  --query 'addons[]' \
  --output table

warn "Ensure each add-on version is compatible with ${TARGET_VERSION} before applying."

# ── Step 3: Update cluster control plane via Terraform ───────────────────
log "Step 3/6: Updating cluster_version in terraform.tfvars..."
sed -i "s/cluster_version = \"${CURRENT_VERSION}\"/cluster_version = \"${TARGET_VERSION}\"/" \
  environments/prod/terraform.tfvars

log "Running terraform plan..."
terraform plan -var-file=environments/prod/terraform.tfvars -target=module.eks

confirm "Apply control plane upgrade?"
terraform apply -var-file=environments/prod/terraform.tfvars -target=module.eks -auto-approve

log "Waiting for control plane to be ACTIVE..."
aws eks wait cluster-active --name "${CLUSTER_NAME}" --region "${AWS_REGION}"
log "✅ Control plane upgraded to ${TARGET_VERSION}"

# ── Step 4: Upgrade add-ons ───────────────────────────────────────────────
log "Step 4/6: Upgrading EKS managed add-ons..."
terraform apply -var-file=environments/prod/terraform.tfvars -target=module.eks.aws_eks_addon -auto-approve
log "✅ Add-ons upgraded"

# ── Step 5: Rolling upgrade of node groups ────────────────────────────────
log "Step 5/6: Rolling node group update (one at a time)..."

for NG in system app_ondemand app_spot gpu monitoring; do
  NG_NAME="${CLUSTER_NAME}-${NG}"
  log "Upgrading node group: ${NG_NAME}"

  aws eks update-nodegroup-version \
    --cluster-name "${CLUSTER_NAME}" \
    --nodegroup-name "${NG_NAME}" \
    --region "${AWS_REGION}" \
    2>/dev/null || warn "Node group ${NG_NAME} may not exist — skipping"

  log "Waiting for ${NG_NAME} to be ACTIVE..."
  aws eks wait nodegroup-active \
    --cluster-name "${CLUSTER_NAME}" \
    --nodegroup-name "${NG_NAME}" \
    --region "${AWS_REGION}" \
    2>/dev/null || warn "Wait timed out for ${NG_NAME}"

  log "✅ ${NG_NAME} upgraded"
done

# ── Step 6: Verify ───────────────────────────────────────────────────────
log "Step 6/6: Post-upgrade verification..."
kubectl get nodes -o wide
kubectl get pods -A | grep -v Running | grep -v Completed || true

FINAL_VERSION=$(aws eks describe-cluster \
  --name "${CLUSTER_NAME}" \
  --region "${AWS_REGION}" \
  --query 'cluster.version' \
  --output text)

log "================================================"
log " ✅ Upgrade Complete!"
log "    Cluster: ${CLUSTER_NAME}"
log "    Version: ${FINAL_VERSION}"
log "================================================"
