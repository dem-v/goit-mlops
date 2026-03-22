terraform {
  backend "s3" {
    bucket  = "mlops-tfstate-demi"
    key     = "eks-vpc-cluster/terraform.tfstate"
    region  = "us-east-1"
    profile = "goit-terraform"
  }
}
