variable "cluster_name" {
  description = "EKS cluster that the ACK and KRO capabilities are attached to."
  type        = string
}

variable "agentcore_role_arns" {
  description = "AgentCore execution role ARNs that ACK may pass to bedrock-agentcore."
  type        = list(string)
}
