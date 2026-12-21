variable "cluster_name" {
  description = "EKS cluster name to install the CloudWatch Observability add-on into."
  type        = string
}

variable "cluster_version" {
  description = "Kubernetes version of the cluster, used to select a compatible add-on version."
  type        = string
}

variable "log_retention_days" {
  description = "Retention in days for the container log groups created for the add-on."
  type        = number
  default     = 30
}

variable "tags" {
  description = "Tags applied to all resources in this module."
  type        = map(string)
  default     = {}
}
