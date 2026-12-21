terraform {
  required_providers {
    aws = {
      source = "hashicorp/aws"
    }
  }
}

data "aws_partition" "current" {}

data "aws_eks_addon_version" "cloudwatch_observability" {
  addon_name         = "amazon-cloudwatch-observability"
  kubernetes_version = var.cluster_version
  most_recent        = true
}

# Log groups are created up front so retention is managed by Terraform.
# The add-on's agents write to these groups. Deletion protection is disabled
# so `terraform destroy` removes the groups and all their events.
resource "aws_cloudwatch_log_group" "container" {
  for_each = toset(["application", "dataplane", "host", "performance"])

  name                        = "/aws/containerinsights/${var.cluster_name}/${each.key}"
  retention_in_days           = var.log_retention_days
  deletion_protection_enabled = false

  tags = var.tags
}

# Pod Identity role for the add-on's service accounts (no OIDC/IRSA needed).
data "aws_iam_policy_document" "pod_identity_assume" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "cloudwatch_observability" {
  name               = "${var.cluster_name}-cloudwatch-observability"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume.json

  tags = var.tags
}

resource "aws_iam_role_policy_attachment" "cloudwatch_agent" {
  role       = aws_iam_role.cloudwatch_observability.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_eks_pod_identity_association" "service_accounts" {
  for_each = toset(["cloudwatch-agent", "fluent-bit"])

  cluster_name    = var.cluster_name
  namespace       = "amazon-cloudwatch"
  service_account = each.key
  role_arn        = aws_iam_role.cloudwatch_observability.arn
}

resource "aws_eks_addon" "cloudwatch_observability" {
  cluster_name                = var.cluster_name
  addon_name                  = "amazon-cloudwatch-observability"
  addon_version               = data.aws_eks_addon_version.cloudwatch_observability.version
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  depends_on = [
    aws_eks_pod_identity_association.service_accounts,
    aws_cloudwatch_log_group.container,
    aws_iam_role_policy_attachment.cloudwatch_agent,
  ]

  tags = var.tags
}
