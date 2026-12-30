output "security_group_id" {
  description = "Security group that the ACK-created DB instance attaches to."
  value       = aws_security_group.capability_db.id
}
