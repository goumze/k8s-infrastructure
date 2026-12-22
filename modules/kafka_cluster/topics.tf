locals {
  # --configs takes a base64 string. The JSON encoding of the map is assumed; see UBER_LITE_APPROACH.md.
  topic_configs_arg = {
    for name, topic in var.topics :
    name => length(topic.config) > 0 ? " --configs ${base64encode(jsonencode(topic.config))}" : ""
  }
}

# Topics are created through the control-plane API, so no broker connectivity is needed.
# Re-running create-topic fails when the topic exists, so the fallback describe-topic
# makes a re-apply succeed. Config changes do not update an existing topic.
resource "terraform_data" "topic" {
  for_each = var.topics

  triggers_replace = {
    cluster_arn        = aws_msk_cluster.main.arn
    partitions         = each.value.partitions
    replication_factor = each.value.replication_factor
    configs            = local.topic_configs_arg[each.key]
  }

  provisioner "local-exec" {
    command = "aws kafka create-topic --cluster-arn ${aws_msk_cluster.main.arn} --topic-name ${each.key} --partition-count ${each.value.partitions} --replication-factor ${each.value.replication_factor}${local.topic_configs_arg[each.key]} || aws kafka describe-topic --cluster-arn ${aws_msk_cluster.main.arn} --topic-name ${each.key}"
  }
}
