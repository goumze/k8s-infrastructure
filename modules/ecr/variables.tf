variable "region" {
  description = "Region where the private ECR repository is created and the image is pushed."
  type        = string
}

variable "repository_name" {
  description = "Name of the private ECR repository that holds the financial API image."
  type        = string
}

variable "source_dir" {
  description = "Build context directory for the image (contains the Dockerfile)."
  type        = string
}

variable "image_tag" {
  description = "Tag pushed for the image; must match the tag set in the financial-services chart values."
  type        = string
}
