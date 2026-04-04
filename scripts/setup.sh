#!/bin/bash
# Full infrastructure setup script for goit-mlops
# Handles all known issues from previous deployments
set -e

PROFILE="goit-terraform"
REGION="us-east-1"
CLUSTER_NAME="goit"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC}  $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; }

# ============================================================
# Phase 1: EKS + VPC
# ============================================================
info "Phase 1: EKS + VPC"
cd "$ROOT_DIR/eks-vpc-cluster"
terraform init -reconfigure

# Fix: import KMS alias if it already exists in AWS (re-deploy scenario)
if aws kms list-aliases --profile $PROFILE --region $REGION \
     --query "Aliases[?AliasName=='alias/eks/$CLUSTER_NAME'].AliasName" \
     --output text 2>/dev/null | grep -q "alias/eks/$CLUSTER_NAME"; then
  warn "KMS alias already exists — importing into state"
  terraform import \
    'module.eks.module.kms.aws_kms_alias.this["cluster"]' \
    "alias/eks/$CLUSTER_NAME" 2>/dev/null || true
fi

# Fix: import CloudWatch log group if it already exists
if aws logs describe-log-groups \
     --log-group-name-prefix "/aws/eks/$CLUSTER_NAME/cluster" \
     --profile $PROFILE --region $REGION \
     --query 'logGroups[0].logGroupName' --output text 2>/dev/null \
   | grep -q "/aws/eks"; then
  warn "CloudWatch log group already exists — importing into state"
  terraform import \
    'module.eks.aws_cloudwatch_log_group.this[0]' \
    "/aws/eks/$CLUSTER_NAME/cluster" 2>/dev/null || true
fi

terraform apply -auto-approve

# ============================================================
# Update kubeconfig
# ============================================================
info "Updating kubeconfig"
aws eks update-kubeconfig --name $CLUSTER_NAME --region $REGION --profile $PROFILE

# ============================================================
# Fix: EKS addon race condition
# Nodes can start before CNI is ready — ensure addons exist
# ============================================================
info "Verifying EKS addons (race condition fix)"
sleep 20

for ADDON in vpc-cni kube-proxy coredns; do
  STATUS=$(aws eks describe-addon \
    --cluster-name $CLUSTER_NAME --addon-name $ADDON \
    --profile $PROFILE --region $REGION \
    --query 'addon.status' --output text 2>/dev/null || echo "NOT_FOUND")

  if [ "$STATUS" = "NOT_FOUND" ]; then
    warn "Addon $ADDON missing — creating"
    aws eks create-addon \
      --cluster-name $CLUSTER_NAME --addon-name $ADDON \
      --region $REGION --profile $PROFILE
    terraform import \
      "module.eks.module.eks.aws_eks_addon.this[\"$ADDON\"]" \
      "$CLUSTER_NAME:$ADDON" 2>/dev/null || true
  else
    info "Addon $ADDON: $STATUS"
  fi
done

# ============================================================
# Wait for nodes
# ============================================================
info "Waiting for nodes to be Ready (up to 5 min)"
kubectl wait --for=condition=Ready nodes --all --timeout=300s

# ============================================================
# Phase 2: ArgoCD — always two-phase apply
# Phase 1: deploy Helm release first (CRDs must exist before kubernetes_manifest)
# Phase 2: deploy ApplicationSet + apps Application
# ============================================================
info "Phase 2: ArgoCD — step 1 (Helm release only)"
cd "$ROOT_DIR/eks-vpc-cluster/argocd"
terraform init -reconfigure
terraform apply -target=helm_release.argo -auto-approve

info "Phase 2: ArgoCD — step 2 (ApplicationSet + apps)"
terraform apply -auto-approve

# ============================================================
# Wait for ArgoCD and applications to sync
# ============================================================
info "Waiting for ArgoCD pods (up to 3 min)"
kubectl wait --for=condition=Ready pods \
  -l app.kubernetes.io/name=argocd-server \
  -n infra-tools --timeout=180s

info "Waiting for applications to sync (60s)"
sleep 60
kubectl get applications -n infra-tools

# ============================================================
# Summary
# ============================================================
info "Setup complete!"
echo ""
echo "Port-forward commands:"
echo "  kubectl port-forward svc/aiops-inference         -n application  8000:8000"
echo "  kubectl port-forward svc/mlflow                  -n application  5000:5000"
echo "  kubectl port-forward svc/minio                   -n application  9000:9000"
echo "  kubectl port-forward svc/prometheus-pushgateway  -n monitoring   9091:9091"
echo "  kubectl port-forward svc/prometheus-operator-grafana -n infra-tools 3000:80"
echo "  kubectl port-forward svc/prometheus-operator-prometheus -n infra-tools 9090:9090"
