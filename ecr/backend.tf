terraform {
  backend "s3" {
    bucket  = "goutam-terraform-state-251850081286-ap-south-1-an"
    key     = "k8s_infrastructure_fictional_bank/ecr/terraform.tfstate"
    region  = "ap-south-1"
    encrypt = true
  }
}
