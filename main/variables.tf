variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "ap-south-1"
}

variable "cluster_version" {
  description = "Kubernetes cluster version"
  type        = string
  default     = "1.37"
}

variable "bootstrap_self_managed_addons" {
  description = "Set false for an EKS Auto Mode cluster, which provides its own networking, storage and load balancing add-ons."
  type        = bool
  default     = false
}

variable "ci_principal_arn" {
  description = "IAM user or role ARN used by CI to manage the cluster (EKS access entry). Null skips it."
  type        = string
  default     = null
}

variable "msk_public_access_enabled" {
  description = "Turns on public MSK broker access so topics can be created from CI. Keep false for the first apply (AWS rejects public access at cluster creation), then apply with true."
  type        = bool
  default     = false
}

variable "argocd_identity_admin" {
  description = "Identity Center administrator details for the Argo CD capability, supplied by the ARGOCD_IDENTITY_ADMIN secret in CI."
  type = object({
    user_name    = string
    display_name = string
    given_name   = string
    family_name  = string
    email        = string
  })
  sensitive = true
}
