variable "cluster_name" {
  description = "EKS cluster name"
  type        = string
  default     = "goit"
}

variable "cluster_version" {
  description = "Kubernetes version"
  type        = string
  default     = "1.31"
}

variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "vpc_id" {
  description = "VPC ID — passed from root module. If empty, read from remote state."
  type        = string
  default     = ""
}

variable "subnet_ids" {
  description = "Subnet IDs — passed from root module. If empty, read from remote state."
  type        = list(string)
  default     = []
}
