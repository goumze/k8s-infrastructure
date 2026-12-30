locals {
  identifier = "${var.name_prefix}-capability-db"
}

# Network-level access only. The RDS instance and its subnet group are created by ACK through the CapabilityDatabase RGD.
# Only EKS nodes and the cluster can reach PostgreSQL. No egress rules are needed.
resource "aws_security_group" "capability_db" {
  name        = "${local.identifier}-sg"
  description = "Allows PostgreSQL from the EKS cluster and nodes only"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${local.identifier}-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "postgres_from_eks" {
  for_each = var.allowed_security_group_ids

  security_group_id            = aws_security_group.capability_db.id
  referenced_security_group_id = each.value
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "PostgreSQL from EKS"
}
