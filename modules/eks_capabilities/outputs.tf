output "ack_capability_name" {
  description = "Name of the ACK capability."
  value       = aws_eks_capability.ack.capability_name
}

output "kro_capability_name" {
  description = "Name of the KRO capability."
  value       = aws_eks_capability.kro.capability_name
}
