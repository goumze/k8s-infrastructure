output "role_arn" {
  description = "IRSA role ARN annotated on the capability ServiceAccount."
  value       = aws_iam_role.capability.arn
}
