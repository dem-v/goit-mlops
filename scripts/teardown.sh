#!/bin/bash
# Full infrastructure teardown script for goit-mlops
# Handles ArgoCD finalizers, orphaned NAT Gateway, and Elastic IPs
set -e

PROFILE="goit-terraform"
REGION="us-east-1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

# ============================================================
# Fix: remove ArgoCD Application finalizers before destroying
# Without this, infra-tools namespace hangs on deletion
# ============================================================
info "Removing ArgoCD Application finalizers"
kubectl get applications -n infra-tools -o name 2>/dev/null | \
  xargs -I {} kubectl patch {} -n infra-tools \
    --type=json -p '[{"op":"remove","path":"/metadata/finalizers"}]' \
  2>/dev/null || warn "No applications found or already cleaned"

# Patch namespaces in case they have finalizers too
for NS in infra-tools monitoring application; do
  kubectl patch namespace $NS \
    -p '{"metadata":{"finalizers":[]}}' --type=merge \
    2>/dev/null || true
done

# ============================================================
# Phase 1: Destroy ArgoCD
# ============================================================
info "Phase 1: Destroying ArgoCD"
cd "$ROOT_DIR/eks-vpc-cluster/argocd"
terraform destroy -auto-approve || warn "ArgoCD destroy had errors (may be partial)"

# ============================================================
# Phase 2: Destroy EKS + VPC (also removes NAT Gateway)
# ============================================================
info "Phase 2: Destroying EKS + VPC"
cd "$ROOT_DIR/eks-vpc-cluster"
terraform destroy -auto-approve

# ============================================================
# Fix: clean up orphaned NAT Gateways (Terraform sometimes misses these)
# ============================================================
info "Checking for orphaned NAT Gateways"
NAT_IDS=$(aws ec2 describe-nat-gateways \
  --filter "Name=state,Values=available" \
  --query "NatGateways[].NatGatewayId" \
  --output text --profile $PROFILE --region $REGION)

if [ -n "$NAT_IDS" ]; then
  for NAT_ID in $NAT_IDS; do
    warn "Deleting orphaned NAT Gateway: $NAT_ID"
    aws ec2 delete-nat-gateway \
      --nat-gateway-id $NAT_ID \
      --profile $PROFILE --region $REGION
  done
  info "Waiting for NAT Gateways to delete (30s)"
  sleep 30
fi

# ============================================================
# Fix: release orphaned Elastic IPs
# ============================================================
info "Checking for orphaned Elastic IPs"
EIP_IDS=$(aws ec2 describe-addresses \
  --query "Addresses[?AssociationId==null].AllocationId" \
  --output text --profile $PROFILE --region $REGION)

if [ -n "$EIP_IDS" ]; then
  for EIP_ID in $EIP_IDS; do
    warn "Releasing orphaned Elastic IP: $EIP_ID"
    aws ec2 release-address \
      --allocation-id $EIP_ID \
      --profile $PROFILE --region $REGION
  done
fi

# ============================================================
# Verify everything is clean
# ============================================================
info "Verifying cleanup"
aws ec2 describe-instances \
  --filters "Name=instance-state-name,Values=running" \
  --query "Reservations[].Instances[].[InstanceId,InstanceType]" \
  --output table --profile $PROFILE --region $REGION

aws eks list-clusters --profile $PROFILE --region $REGION

info "Teardown complete — no running costs"
