output "repository_url" {
  description = "Private ECR repository URL (account.dkr.ecr.region.amazonaws.com/name), without a tag."
  value       = aws_ecr_repository.this.repository_url
}

output "agents_repository_url" {
  description = "Private ECR repository URL for the agent and MCP images, without a tag."
  value       = aws_ecr_repository.agents.repository_url
}
