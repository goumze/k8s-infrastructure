variable "repository_names" {
  description = "ECR repository names to create, one per service image."
  type        = list(string)
}

variable "force_delete" {
  description = "Allow repositories to be deleted while they still contain images."
  type        = bool
  default     = false
}

variable "untagged_image_retention" {
  description = "Number of untagged images kept per repository by the lifecycle policy."
  type        = number
  default     = 5
}
