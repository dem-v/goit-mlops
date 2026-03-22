# eks-vpc-cluster

Terraform infrastructure for an EKS cluster with a VPC on AWS.

## Structure

```
eks-vpc-cluster/
├── main.tf          # Root module — calls vpc/ and eks/
├── variables.tf
├── outputs.tf
├── terraform.tf
├── backend.tf
├── vpc/             # VPC module (terraform-aws-modules/vpc/aws)
└── eks/             # EKS module (terraform-aws-modules/eks/aws, 2 node groups)
```

## Prerequisites

- Terraform >= 1.5.0
- AWS CLI v2 configured with profile `goit-terraform`
- S3 bucket `mlops-tfstate-demi` created (see `../storage/`)

## Usage

### Option A — Deploy everything from root

```bash
cd eks-vpc-cluster
terraform init
terraform plan
terraform apply

# View outputs after apply
terraform output
```

### Option B — Deploy modules independently

```bash
# 1. VPC first
cd vpc && terraform init && terraform apply

# 2. EKS after VPC state is in S3
cd ../eks && terraform init && terraform apply
```

### Connect kubectl

```bash
aws eks update-kubeconfig --region us-east-1 --name goit --profile goit-terraform
kubectl get nodes
```

### Destroy

From root (destroys both at once):
```bash
cd eks-vpc-cluster
terraform destroy
```

Or independently (reverse order):
```bash
cd eks-vpc-cluster/eks && terraform destroy
cd ../vpc              && terraform destroy
```
