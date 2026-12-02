# Pod Identity for the LiteLLM proxy so it can call Bedrock. Mirrors the per-agent
# roles in agents.tf, scoped to model invocation only.
resource "aws_iam_role" "litellm" {
  name               = "${var.cluster_name}-litellm"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume_role.json
  tags               = var.tags
}

data "aws_iam_policy_document" "litellm" {
  statement {
    sid = "BedrockInvoke"
    actions = [
      "bedrock:InvokeModel",
      "bedrock:InvokeModelWithResponseStream",
      "bedrock:Converse",
      "bedrock:ConverseStream",
    ]
    resources = [
      "arn:aws:bedrock:*::foundation-model/*",
      "arn:aws:bedrock:*:*:inference-profile/*",
    ]
  }
}

resource "aws_iam_role_policy" "litellm" {
  name   = "bedrock-invoke"
  role   = aws_iam_role.litellm.id
  policy = data.aws_iam_policy_document.litellm.json
}

resource "aws_eks_pod_identity_association" "litellm" {
  cluster_name    = var.cluster_name
  namespace       = "litellm"
  service_account = "litellm"
  role_arn        = aws_iam_role.litellm.arn
}
