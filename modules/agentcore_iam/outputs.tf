output "role_arns" {
  description = "AgentCore execution role ARNs keyed by role (runtime, memory, browser, gateway)."
  value       = { for k, role in aws_iam_role.agentcore : k => role.arn }
}
