output "guardrail_id" {
  description = "Bedrock guardrail ID passed to ApplyGuardrail."
  value       = aws_bedrock_guardrail.pii.guardrail_id
}

output "guardrail_version" {
  description = "Numbered guardrail version passed to ApplyGuardrail."
  value       = aws_bedrock_guardrail_version.pii.version
}

output "role_arn" {
  description = "IRSA role ARN for the pii-redaction ServiceAccount."
  value       = aws_iam_role.pii_redaction.arn
}
