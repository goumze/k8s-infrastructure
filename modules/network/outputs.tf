output "public_subnet_ids" {
  value = [
    aws_subnet.public_1.id,
    aws_subnet.public_2.id,
    aws_subnet.public_3.id,
  ]
}

output "db_subnet_ids" {
  value = [
    aws_subnet.db_1.id,
    aws_subnet.db_2.id,
  ]
}

output "cluster_security_group_id" {
  value = aws_security_group.cluster_sg.id
}

output "node_security_group_id" {
  value = aws_security_group.node_sg.id
}

output "vpc_id" {
  value = aws_vpc.main.id
}
