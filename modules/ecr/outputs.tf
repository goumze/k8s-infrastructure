output "repository_urls" {
  description = "Map of repository name to ECR repository URL, used to tag and push images."
  value       = { for name, repo in aws_ecr_repository.service : name => repo.repository_url }
}
