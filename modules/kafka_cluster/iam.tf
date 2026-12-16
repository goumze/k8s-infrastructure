locals {
  topic_arn_prefix = replace(aws_msk_cluster.main.arn, ":cluster/", ":topic/")
  group_arn_prefix = replace(aws_msk_cluster.main.arn, ":cluster/", ":group/")
}

# One EKS Pod Identity role per pod ServiceAccount. The trust policy names the
# EKS Pod Identity service principal. The aws_eks_pod_identity_association in
# main/kafka_clients.tf binds each role to its ServiceAccount, so no
# ServiceAccount-specific conditions are needed here.
data "aws_iam_policy_document" "kafka_client_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "kafka_client" {
  for_each = var.kafka_clients

  name               = "${var.cluster_name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.kafka_client_assume.json
}

data "aws_iam_policy_document" "kafka_client" {
  for_each = var.kafka_clients

  statement {
    sid       = "Connect"
    actions   = ["kafka-cluster:Connect"]
    resources = [aws_msk_cluster.main.arn]
  }

  dynamic "statement" {
    for_each = length(each.value.produce_topics) > 0 ? [each.value.produce_topics] : []

    content {
      sid       = "ProduceTopics"
      actions   = ["kafka-cluster:DescribeTopic", "kafka-cluster:WriteData"]
      resources = [for t in statement.value : "${local.topic_arn_prefix}/${t}"]
    }
  }

  dynamic "statement" {
    for_each = length(each.value.consume_topics) > 0 ? [each.value.consume_topics] : []

    content {
      sid       = "ConsumeTopics"
      actions   = ["kafka-cluster:DescribeTopic", "kafka-cluster:ReadData"]
      resources = [for t in statement.value : "${local.topic_arn_prefix}/${t}"]
    }
  }

  # AlterGroup covers joining the group and committing offsets, which manual
  # (enable.auto.commit=false) commits depend on.
  dynamic "statement" {
    for_each = length(each.value.consumer_groups) > 0 ? [each.value.consumer_groups] : []

    content {
      sid       = "ConsumerGroups"
      actions   = ["kafka-cluster:DescribeGroup", "kafka-cluster:AlterGroup"]
      resources = [for g in statement.value : "${local.group_arn_prefix}/${g}"]
    }
  }
}

resource "aws_iam_role_policy" "kafka_client" {
  for_each = var.kafka_clients

  name   = "msk-iam-access"
  role   = aws_iam_role.kafka_client[each.key].id
  policy = data.aws_iam_policy_document.kafka_client[each.key].json
}
