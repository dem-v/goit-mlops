terraform {
  backend "s3" {
    bucket         = "mlops-tfstate-demi"
    key            = "eks/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    profile        = "goit-terraform" ## ваша  назва профілю
  }
}
