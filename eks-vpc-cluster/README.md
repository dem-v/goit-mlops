# eks-vpc-cluster

Terraform infrastructure for an EKS cluster with a VPC on AWS, plus ArgoCD deployed via Helm for GitOps.

## Structure

```
eks-vpc-cluster/
├── main.tf          # Root module — calls vpc/ and eks/
├── variables.tf
├── outputs.tf
├── terraform.tf
├── backend.tf
├── vpc/             # VPC module (terraform-aws-modules/vpc/aws ~>5.0)
├── eks/             # EKS module (terraform-aws-modules/eks/aws ~>21.0, 2 node groups)
└── argocd/          # ArgoCD Helm release + ApplicationSet
```

## Prerequisites

- Terraform >= 1.5.0
- AWS CLI v2 configured with profile `goit-terraform`
- kubectl
- S3 bucket `mlops-tfstate-demi` created (see `../storage/`)

### AWS IAM permissions required

The `goit-terraform` IAM user needs at minimum:

- `AmazonVPCFullAccess`
- `AmazonEKSClusterPolicy` + `AmazonEKSWorkerNodePolicy`
- `AmazonEC2FullAccess`
- `IAMFullAccess`
- `AWSKeyManagementServicePowerUser` (EKS uses KMS for envelope encryption)
- `AmazonS3FullAccess` (Terraform remote state)

---

## Deploy

### Step 1 — VPC + EKS

```bash
cd eks-vpc-cluster
terraform init
terraform apply
```

Remote state is stored at `s3://mlops-tfstate-demi/eks-vpc-cluster/terraform.tfstate`.

### Step 2 — Connect kubectl

```bash
aws eks update-kubeconfig --region us-east-1 --name goit --profile goit-terraform
kubectl get nodes
```

Nodes should be `Ready`. If they show `NotReady` with reason `cni plugin not initialized`,
the vpc-cni addon was not installed — see **Known Issues** below.

### Step 3 — Deploy ArgoCD (two-phase apply)

The `kubernetes_manifest` resource validates CRDs at plan time, so ArgoCD must be installed
before the ApplicationSet can be created. Use `-target` for the first apply:

```bash
cd argocd
terraform init

# Phase 1: install ArgoCD (registers CRDs)
terraform apply -target=helm_release.argo

# Phase 2: create ApplicationSet
terraform apply
```

### Step 4 — Access ArgoCD UI

Check that all pods are running:

```bash
kubectl get pods -n infra-tools
```

Get the initial admin password:

```bash
kubectl -n infra-tools get secret argocd-initial-admin-secret \
  -o jsonpath="{.data.password}" | base64 -d
```

Open a port-forward tunnel:

```bash
kubectl port-forward svc/argocd-server -n infra-tools 8080:80
```

Open http://localhost:8080 in a browser and log in:

- **username:** `admin`
- **password:** output from the command above

### Step 5 — Verify the GitOps deployment

Check that the ApplicationSet was created and applications are synced:

```bash
kubectl get applicationsets -n infra-tools
kubectl get applications -n infra-tools
```

Check that workloads deployed by ArgoCD are running:

```bash
kubectl get pods -n application
```

GitOps manifests repository: https://github.com/dem-v/goit-argo

---

## Destroy order

Destroy in reverse order to avoid dependency errors:

```bash
# 1. ArgoCD
cd argocd && terraform destroy

# 2. EKS + VPC (from root)
cd ..
terraform destroy
```

Or step by step if deployed independently:
```bash
cd eks-vpc-cluster/eks && terraform destroy
cd ../vpc              && terraform destroy
```

Finally, remove the S3 state bucket if no longer needed:
```bash
cd ../storage && terraform destroy
```

---

## Known Issues

### vpc-cni addon not installed on first apply

**Symptom:** Nodes are `NotReady`, `kubectl get pods -A` shows no pods,
`aws eks list-addons --cluster-name goit` returns `[]`.

**Root cause:** Terraform creates addons and node groups in parallel (both depend only on the
cluster). If node groups finish first, nodes start without the CNI plugin binary and stay
`NotReady` indefinitely.

**Fix:** Run `terraform apply` again — the cluster now exists so Terraform will install addons,
then reconcile node groups. If addons are still missing, import them manually:

```bash
aws eks create-addon --cluster-name goit --addon-name vpc-cni    --region us-east-1 --profile goit-terraform
aws eks create-addon --cluster-name goit --addon-name kube-proxy --region us-east-1 --profile goit-terraform
aws eks create-addon --cluster-name goit --addon-name coredns    --region us-east-1 --profile goit-terraform

# Import into Terraform state so apply doesn't conflict
terraform import 'module.eks.module.eks.aws_eks_addon.this["vpc-cni"]'    goit:vpc-cni
terraform import 'module.eks.module.eks.aws_eks_addon.this["kube-proxy"]' goit:kube-proxy
terraform import 'module.eks.module.eks.aws_eks_addon.this["coredns"]'    goit:coredns

terraform apply
```

If old nodes remain stuck, terminate them — the ASG will replace them with fresh nodes that
will find CNI already running:

```bash
# List node instance IDs
kubectl get nodes -o wide

aws ec2 terminate-instances --instance-ids <id1> <id2> \
  --region us-east-1 --profile goit-terraform
```

### ArgoCD: CRD not found on first apply

**Symptom:** `Error: API did not recognize GroupVersionKind ... no matches for kind "ApplicationSet"`

**Root cause:** `kubernetes_manifest` validates CRDs at plan time, before the Helm chart runs.

**Fix:** Two-phase apply as described in Step 3 above.

### AWS CLI v1 generates invalid kubeconfig

**Symptom:** `exec plugin: invalid apiVersion "client.authentication.k8s.io/v1alpha1"`

**Fix:** Install AWS CLI v2.

```bash
curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o awscliv2.zip
unzip awscliv2.zip
sudo ./aws/install --update
aws --version   # must show aws-cli/2.x.x
```

Then regenerate kubeconfig:
```bash
aws eks update-kubeconfig --region us-east-1 --name goit --profile goit-terraform
```
