variable "repository_name" {
  description = "Name of the private ECR repository that holds the financial API image."
  type        = string
}

variable "agents_repository_name" {
  description = "Name of the private ECR repository that holds the agent and MCP images."
  type        = string
  default     = "financial-services-agents"
}
