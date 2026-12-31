variable "name_prefix" {
  description = "Prefix for IAM resource names."
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the EKS OIDC provider used for IRSA."
  type        = string
}

variable "oidc_issuer_url" {
  description = "EKS OIDC issuer URL (https://...)."
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace the capability apps run in."
  type        = string
}

variable "service_account_name" {
  description = "Kubernetes ServiceAccount the capability apps run as."
  type        = string
}

variable "db_secret_arn" {
  description = "Secrets Manager ARN of the RDS master credentials."
  type        = string
}
