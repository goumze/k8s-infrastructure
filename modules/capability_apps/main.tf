locals {
  # IRSA trust conditions key on the issuer host without the scheme.
  oidc_issuer_host = replace(var.oidc_issuer_url, "https://", "")
}

data "aws_iam_policy_document" "capability_assume_role" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account_name}"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

# The apps read the RDS-managed master secret to build their connection string.
data "aws_iam_policy_document" "read_db_secret" {
  statement {
    sid       = "ReadCapabilityDbSecret"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.db_secret_arn]
  }
}

resource "aws_iam_role" "capability" {
  name               = "${var.name_prefix}-capability"
  assume_role_policy = data.aws_iam_policy_document.capability_assume_role.json
}

resource "aws_iam_role_policy" "capability" {
  name   = "read-db-secret"
  role   = aws_iam_role.capability.id
  policy = data.aws_iam_policy_document.read_db_secret.json
}
