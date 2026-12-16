locals {
  oidc_host        = replace(var.oidc_issuer_url, "https://", "")
  topic_arn_prefix = replace(aws_msk_cluster.main.arn, ":cluster/", ":topic/")
  group_arn_prefix = replace(aws_msk_cluster.main.arn, ":cluster/", ":group/")
}

# One IRSA role per pod ServiceAccount, trusted only by that ServiceAccount.
data "aws_iam_policy_document" "kafka_client_assume" {
  for_each = var.kafka_clients

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${each.key}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "kafka_client" {
  for_each = var.kafka_clients

  name               = "${var.cluster_name}-${each.key}"
  assume_role_policy = data.aws_iam_policy_document.kafka_client_assume[each.key].json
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
