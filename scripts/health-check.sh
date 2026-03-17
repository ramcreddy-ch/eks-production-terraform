#!/usr/bin/env bash
##############################################################################
# scripts/health-check.sh
# Author : Ram
# Purpose: Comprehensive cluster health check — run post-deploy or on-call
##############################################################################
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-ram-prod-eks}"
AWS_REGION="${AWS_REGION:-us-east-1}"

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'; BLUE='\033[0;34m'; NC='\033[0m'
PASS=0; FAIL=0; WARN=0

check()  { echo -e "  ${GREEN}✅ PASS${NC}  $*"; ((PASS++)) || true; }
fail()   { echo -e "  ${RED}❌ FAIL${NC}  $*"; ((FAIL++)) || true; }
warn()   { echo -e "  ${YELLOW}⚠️  WARN${NC}  $*"; ((WARN++)) || true; }
section(){ echo -e "\n${BLUE}══ $* ══${NC}"; }

echo "================================================================"
echo " EKS Cluster Health Check — ${CLUSTER_NAME}"
echo " Time: $(date)"
echo "================================================================"

# ── Control Plane ──────────────────────────────────────────────────────────
section "Control Plane"
STATUS=$(aws eks describe-cluster \
  --name "${CLUSTER_NAME}" \
  --region "${AWS_REGION}" \
  --query 'cluster.status' --output text)
[[ "$STATUS" == "ACTIVE" ]] && check "Cluster status: ACTIVE" || fail "Cluster status: ${STATUS}"

# ── Nodes ──────────────────────────────────────────────────────────────────
section "Node Health"
TOTAL=$(kubectl get nodes --no-headers 2>/dev/null | wc -l)
READY=$(kubectl get nodes --no-headers 2>/dev/null | grep -c " Ready" || true)
NOT_READY=$((TOTAL - READY))
[[ "$NOT_READY" -eq 0 ]] && check "All ${TOTAL} nodes Ready" || fail "${NOT_READY}/${TOTAL} nodes NOT Ready"

# Check node conditions
kubectl get nodes -o json 2>/dev/null | \
  jq -r '.items[] | select(.status.conditions[] | select(.type != "Ready" and .status == "True")) | .metadata.name' | \
  while read -r node; do
    warn "Node ${node} has non-Ready conditions"
  done

# ── System Pods ────────────────────────────────────────────────────────────
section "System Pods"
for ns in kube-system cert-manager external-dns monitoring logging argocd; do
  RUNNING=$(kubectl get pods -n "${ns}" --no-headers 2>/dev/null | grep -c "Running" || true)
  FAILING=$(kubectl get pods -n "${ns}" --no-headers 2>/dev/null | grep -cE "Error|CrashLoopBackOff|OOMKilled|Evicted" || true)
  if [[ "$FAILING" -gt 0 ]]; then
    fail "${ns}: ${FAILING} failing pods"
    kubectl get pods -n "${ns}" --no-headers | grep -E "Error|CrashLoopBackOff|OOMKilled|Evicted"
  else
    check "${ns}: ${RUNNING} pods Running"
  fi
done

# ── Core Add-ons ──────────────────────────────────────────────────────────
section "EKS Add-ons"
for addon in coredns kube-proxy vpc-cni aws-ebs-csi-driver; do
  STATUS=$(aws eks describe-addon \
    --cluster-name "${CLUSTER_NAME}" \
    --addon-name "${addon}" \
    --region "${AWS_REGION}" \
    --query 'addon.status' --output text 2>/dev/null || echo "NOT_FOUND")
  [[ "$STATUS" == "ACTIVE" ]] && check "${addon}: ${STATUS}" || warn "${addon}: ${STATUS}"
done

# ── Persistent Volumes ────────────────────────────────────────────────────
section "Persistent Volumes"
FAILED_PV=$(kubectl get pv --no-headers 2>/dev/null | grep -cE "Failed|Released" || true)
[[ "$FAILED_PV" -eq 0 ]] && check "No failed PVs" || fail "${FAILED_PV} failed/released PVs"

PENDING_PVC=$(kubectl get pvc -A --no-headers 2>/dev/null | grep -c "Pending" || true)
[[ "$PENDING_PVC" -eq 0 ]] && check "No pending PVCs" || warn "${PENDING_PVC} PVCs still Pending"

# ── Networking ─────────────────────────────────────────────────────────────
section "Networking"
INGRESS_IPS=$(kubectl get ingress -A --no-headers 2>/dev/null | grep -c "<none>" || true)
[[ "$INGRESS_IPS" -eq 0 ]] && check "All Ingress resources have IPs" || warn "${INGRESS_IPS} Ingress resources missing IP"

LB_PENDING=$(kubectl get svc -A --no-headers 2>/dev/null | grep "LoadBalancer" | grep -c "<pending>" || true)
[[ "$LB_PENDING" -eq 0 ]] && check "All LoadBalancer services have IPs" || warn "${LB_PENDING} services pending IP"

# ── Certificates ──────────────────────────────────────────────────────────
section "Certificates"
NOT_READY_CERTS=$(kubectl get certificates -A --no-headers 2>/dev/null | grep -c "False" || true)
[[ "$NOT_READY_CERTS" -eq 0 ]] && check "All certificates Ready" || fail "${NOT_READY_CERTS} certificates NOT Ready"

# ── Velero Backups ────────────────────────────────────────────────────────
section "Backups (Velero)"
LAST_BACKUP=$(kubectl get backups -n velero --no-headers 2>/dev/null | tail -1 | awk '{print $1, $2}' || echo "N/A")
FAILED_BACKUPS=$(kubectl get backups -n velero --no-headers 2>/dev/null | grep -c "Failed" || true)
[[ "$FAILED_BACKUPS" -eq 0 ]] && check "No failed Velero backups. Latest: ${LAST_BACKUP}" || \
  fail "${FAILED_BACKUPS} failed backups"

# ── Summary ────────────────────────────────────────────────────────────────
echo ""
echo "================================================================"
echo -e " RESULTS:  ${GREEN}${PASS} passed${NC}  ${YELLOW}${WARN} warnings${NC}  ${RED}${FAIL} failures${NC}"
echo "================================================================"

[[ "$FAIL" -eq 0 ]] && exit 0 || exit 1
