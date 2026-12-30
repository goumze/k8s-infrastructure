locals {
  identifier = "${var.name_prefix}-capability-db"
}

resource "aws_db_subnet_group" "capability" {
  name       = "${local.identifier}-subnets"
  subnet_ids = var.db_subnet_ids
}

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
  for_each = toset(var.allowed_security_group_ids)

  security_group_id            = aws_security_group.capability_db.id
  referenced_security_group_id = each.value
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "PostgreSQL from EKS"
}

# Forces TLS for every client connection. Customer banking data stays encrypted in transit.
resource "aws_db_parameter_group" "capability" {
  name        = "${local.identifier}-pg16"
  family      = "postgres16"
  description = "Capability database parameters"

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }
}

# The master password is generated and rotated by Secrets Manager, so it never appears in Terraform state.
resource "aws_db_instance" "capability" {
  identifier = local.identifier

  engine         = "postgres"
  engine_version = var.engine_version
  instance_class = var.instance_class

  db_name                     = var.db_name
  username                    = var.master_username
  manage_master_user_password = true

  allocated_storage     = var.allocated_storage
  max_allocated_storage = var.max_allocated_storage
  storage_type          = "gp3"
  storage_encrypted     = true

  multi_az               = var.multi_az
  publicly_accessible    = false
  db_subnet_group_name   = aws_db_subnet_group.capability.name
  vpc_security_group_ids = [aws_security_group.capability_db.id]
  parameter_group_name   = aws_db_parameter_group.capability.name

  backup_retention_period    = var.backup_retention_period
  auto_minor_version_upgrade = true
  copy_tags_to_snapshot      = true

  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.identifier}-final"
}
