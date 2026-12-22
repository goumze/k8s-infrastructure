data "aws_region" "current" {}

resource "aws_msk_cluster" "main" {
  cluster_name = var.cluster_name
  # The ".kraft" suffix selects KRaft metadata mode instead of ZooKeeper.
  kafka_version          = var.kafka_version
  number_of_broker_nodes = var.broker_count

  broker_node_group_info {
    instance_type   = var.instance_type
    client_subnets  = var.subnet_ids
    security_groups = [aws_security_group.brokers.id]

    storage_info {
      ebs_storage_info {
        volume_size = var.ebs_volume_size_gb
      }
    }

    # AWS rejects public access at creation, so it starts as DISABLED and is
    # switched on in a later apply (see public_access_enabled).
    connectivity_info {
      public_access {
        type = var.public_access_enabled ? "SERVICE_PROVIDED_EIPS" : "DISABLED"
      }
    }
  }

  client_authentication {
    sasl {
      iam = true
    }
  }

  encryption_info {
    encryption_in_transit {
      client_broker = "TLS"
      in_cluster    = true
    }
  }

  enhanced_monitoring = "DEFAULT"
}

resource "aws_security_group" "brokers" {
  name        = "${var.cluster_name}-brokers-sg"
  description = "Security group for MSK brokers"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.cluster_name}-brokers-sg"
  }
}

resource "aws_vpc_security_group_ingress_rule" "clients_iam" {
  security_group_id            = aws_security_group.brokers.id
  referenced_security_group_id = var.client_security_group_id
  from_port                    = 9098
  to_port                      = 9098
  ip_protocol                  = "tcp"
  description                  = "Kafka clients over IAM SASL/TLS"
}

resource "aws_vpc_security_group_ingress_rule" "public_iam" {
  count             = var.public_access_enabled ? 1 : 0
  security_group_id = aws_security_group.brokers.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 9198
  to_port           = 9198
  ip_protocol       = "tcp"
  description       = "Public Kafka clients over IAM SASL/TLS (topic apply from GitHub Actions)"
}

resource "aws_vpc_security_group_ingress_rule" "brokers_self" {
  security_group_id            = aws_security_group.brokers.id
  referenced_security_group_id = aws_security_group.brokers.id
  ip_protocol                  = "-1"
  description                  = "Broker to broker replication and KRaft controller traffic"
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.brokers.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

module "kafka_topic" {
  source   = "../kafka_topic"
  for_each = var.public_access_enabled ? var.topics : {}

  name               = each.key
  partitions         = each.value.partitions
  replication_factor = each.value.replication_factor
  config             = each.value.config
  depends_on         = [aws_msk_cluster.main, aws_security_group.brokers]
}
