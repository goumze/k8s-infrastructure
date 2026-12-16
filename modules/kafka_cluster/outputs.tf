output "cluster_arn" {
  description = "MSK cluster ARN"
  value       = aws_msk_cluster.main.arn
}

output "bootstrap_brokers_sasl_iam" {
  description = "Bootstrap broker string for IAM SASL/TLS clients (port 9098)"
  value       = aws_msk_cluster.main.bootstrap_brokers_sasl_iam
}

output "kafka_client_role_arns" {
  description = "IRSA role ARN per pod ServiceAccount name, for the eks.amazonaws.com/role-arn annotation."
  value       = { for name, role in aws_iam_role.kafka_client : name => role.arn }
}
