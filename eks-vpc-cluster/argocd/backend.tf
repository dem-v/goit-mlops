terraform {
 backend "s3" {
  bucket = "mlops-tfstate-demi"
  key   = "argocd/terraform.tfstate"
  region = "us-east-1"
  profile = "goit-terraform"
 }
}
