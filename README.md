# goit-mlops

## Quick Start

### 1. Install dependencies
```bash
sudo ./install_dev_tools.sh
```

### 2. Save the model
```bash
python save_model.py
```

### 3. Build Docker images
```bash
docker build -f Dockerfile.fat -t ml-fat .
docker build -f Dockerfile.slim -t ml-slim .
```

### 4. Run inference
```bash
docker run --rm -v $(pwd):/data ml-fat  /data/your_image.jpg
docker run --rm -v $(pwd):/data ml-slim /data/your_image.jpg
```

---

## AWS Infrastructure (Terraform + GitOps)

The `eks-vpc-cluster/` directory contains Terraform code to provision:
- S3 backend for remote state (`storage/`)
- VPC with public/private subnets across 2 AZs
- EKS cluster (Kubernetes 1.31) with 2 managed node groups (t3.micro)
- ArgoCD deployed via Helm, watching the `goit-argo` GitOps repository

See [`eks-vpc-cluster/README.md`](eks-vpc-cluster/README.md) for the full deploy guide,
known issues, and destroy order.