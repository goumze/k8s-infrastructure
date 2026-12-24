variable "name_prefix" {
  description = "Prefix for IAM role names."
  type        = string
}

variable "aws_region" {
  description = "Region the AgentCore resources run in."
  type        = string
}

variable "ecr_repository_arn" {
  description = "ARN of the ECR repository that holds the agent images."
  type        = string
}

variable "model_id" {
  description = "Bedrock model id used by the agents."
  type        = string
  default     = "amazon.ergo-1.0"
}
