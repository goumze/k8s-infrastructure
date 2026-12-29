output "repository_urls" {
  description = "Map of repository name to ECR repository URL."
  value       = module.ecr.repository_urls
}
