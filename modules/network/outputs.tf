output "public_subnet_ids" {
  value = [
    aws_subnet.public_1.id,
    aws_subnet.public_2.id,
    aws_subnet.public_3.id,
  ]
}

output "cluster_security_group_id" {
  value = aws_security_group.cluster_sg.id
}

output "node_security_group_id" {
  value = aws_security_group.node_sg.id
}

output "msk_subnet_ids" {
  value = [
    aws_subnet.msk_1.id,
    aws_subnet.msk_2.id,
    aws_subnet.msk_3.id,
  ]
  # Wait for the public route associations so MSK sees public subnets on update.
  depends_on = [
    aws_route_table_association.msk_1,
    aws_route_table_association.msk_2,
    aws_route_table_association.msk_3,
  ]
}

output "vpc_id" {
  value = aws_vpc.main.id
}
