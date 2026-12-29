# Controller logs for ACK and kro are delivered to CloudWatch via vended logs.
# skip_destroy = false (the default) deletes each log group and its contents on
# destroy, so a teardown leaves no log groups behind.

resource "aws_cloudwatch_log_group" "ack" {
  name         = "/aws/eks/${var.cluster_name}/capabilities/ack"
  skip_destroy = false
}

resource "aws_cloudwatch_log_group" "kro" {
  name         = "/aws/eks/${var.cluster_name}/capabilities/kro"
  skip_destroy = false
}

resource "aws_cloudwatch_log_delivery_source" "ack" {
  name         = "${var.cluster_name}-ack-logs"
  log_type     = "EKS_CAPABILITY_ACK_LOGS"
  resource_arn = aws_eks_capability.ack.arn
}

resource "aws_cloudwatch_log_delivery_source" "kro" {
  name         = "${var.cluster_name}-kro-logs"
  log_type     = "EKS_CAPABILITY_KRO_LOGS"
  resource_arn = aws_eks_capability.kro.arn
}

resource "aws_cloudwatch_log_delivery_destination" "ack" {
  name = "${var.cluster_name}-ack-logs"

  delivery_destination_configuration {
    destination_resource_arn = aws_cloudwatch_log_group.ack.arn
  }
}

resource "aws_cloudwatch_log_delivery_destination" "kro" {
  name = "${var.cluster_name}-kro-logs"

  delivery_destination_configuration {
    destination_resource_arn = aws_cloudwatch_log_group.kro.arn
  }
}

resource "aws_cloudwatch_log_delivery" "ack" {
  delivery_source_name     = aws_cloudwatch_log_delivery_source.ack.name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.ack.arn
}

resource "aws_cloudwatch_log_delivery" "kro" {
  delivery_source_name     = aws_cloudwatch_log_delivery_source.kro.name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.kro.arn
}
