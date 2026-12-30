output "endpoint" {
  description = "Writer endpoint hostname."
  value       = aws_db_instance.capability.address
}

output "port" {
  description = "PostgreSQL port."
  value       = aws_db_instance.capability.port
}

output "db_name" {
  description = "Initial database name."
  value       = aws_db_instance.capability.db_name
}

output "master_user_secret_arn" {
  description = "Secrets Manager ARN holding the master credentials (JSON with username and password)."
  value       = aws_db_instance.capability.master_user_secret[0].secret_arn
}

output "security_group_id" {
  description = "Security group attached to the database."
  value       = aws_security_group.capability_db.id
}
