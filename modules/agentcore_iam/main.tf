data "aws_caller_identity" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  # Ergo is a Bedrock foundation model; its ARN has no account id.
  model_arn = "arn:aws:bedrock:*::foundation-model/${var.model_id}"
}

data "aws_iam_policy_document" "agentcore_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["bedrock-agentcore.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [local.account_id]
    }
  }
}

data "aws_iam_policy_document" "logs" {
  statement {
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]
    resources = ["arn:aws:logs:${var.aws_region}:${local.account_id}:log-group:/aws/bedrock-agentcore/*"]
  }
}

data "aws_iam_policy_document" "model_invoke" {
  statement {
    actions   = ["bedrock:InvokeModel", "bedrock:InvokeModelWithResponseStream"]
    resources = [local.model_arn]
  }
}

data "aws_iam_policy_document" "runtime" {
  source_policy_documents = [
    data.aws_iam_policy_document.logs.json,
    data.aws_iam_policy_document.model_invoke.json,
  ]

  statement {
    sid       = "PullAgentImages"
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
    resources = [var.ecr_repository_arn]
  }

  statement {
    sid       = "EcrAuth"
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  # The coordinator agent invokes the specialist runtimes.
  statement {
    sid       = "InvokeSpecialistRuntimes"
    actions   = ["bedrock-agentcore:InvokeAgentRuntime"]
    resources = ["arn:aws:bedrock-agentcore:${var.aws_region}:${local.account_id}:runtime/*"]
  }

  statement {
    sid       = "Observability"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords", "cloudwatch:PutMetricData"]
    resources = ["*"]
  }
}

locals {
  roles = {
    runtime = {
      description = "Execution role for the green agent AgentCore runtimes."
      policy      = data.aws_iam_policy_document.runtime.json
    }
    memory = {
      description = "Execution role for AgentCore Memory."
      policy      = data.aws_iam_policy_document.model_invoke.json
    }
    browser = {
      description = "Execution role for AgentCore Browser."
      policy      = data.aws_iam_policy_document.logs.json
    }
    gateway = {
      description = "Execution role for the AgentCore Gateway (MCP server)."
      policy      = data.aws_iam_policy_document.logs.json
    }
  }
}

resource "aws_iam_role" "agentcore" {
  for_each = local.roles

  name               = "${var.name_prefix}-agentcore-${each.key}"
  description        = each.value.description
  assume_role_policy = data.aws_iam_policy_document.agentcore_assume_role.json
}

resource "aws_iam_role_policy" "agentcore" {
  for_each = local.roles

  name   = "${var.name_prefix}-agentcore-${each.key}"
  role   = aws_iam_role.agentcore[each.key].id
  policy = each.value.policy
}
