output "repository_url" {
  description = "Private ECR repository URL (account.dkr.ecr.region.amazonaws.com/name), without a tag."
  value       = aws_ecr_repository.this.repository_url
}

output "image_uri" {
  description = "Full image reference including the pushed tag."
  value       = local.image_uri
}
