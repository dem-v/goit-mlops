terraform {
 backend "s3" {
  bucket = "mlops-tfstate-demi"
  key  = "global/s3/terraform.tfstate"
  region = "us-east-1"
  profile = "goit-terraform" 
 }
}
