data "aws_iam_policy_document" "capability_assume_role" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["capabilities.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ack" {
  name               = "${var.cluster_name}-ack-capability"
  assume_role_policy = data.aws_iam_policy_document.capability_assume_role.json
}

resource "aws_iam_role" "kro" {
  name               = "${var.cluster_name}-kro-capability"
  assume_role_policy = data.aws_iam_policy_document.capability_assume_role.json
}

# ACK manages AgentCore resources (Memory, Browser, Gateway, AgentRuntime) in AWS.
data "aws_iam_policy_document" "ack" {
  statement {
    sid       = "AgentCoreControlPlane"
    actions   = ["bedrock-agentcore:*"]
    resources = ["*"]
  }

  statement {
    sid       = "PassAgentCoreExecutionRoles"
    actions   = ["iam:PassRole"]
    resources = var.agentcore_role_arns
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["bedrock-agentcore.amazonaws.com"]
    }
  }
}

resource "aws_iam_role_policy" "ack" {
  name   = "agentcore-control-plane"
  role   = aws_iam_role.ack.id
  policy = data.aws_iam_policy_document.ack.json
}

resource "time_sleep" "capability_roles" {
  create_duration = "30s"
  depends_on      = [aws_iam_role_policy.ack, aws_iam_role.kro]
}

# Cluster access for the capability roles so they can reconcile CRs and Secrets.
# Created before the capabilities: a capability stays CREATING with AccessDenied
# until its role has cluster access.
resource "aws_eks_access_policy_association" "ack" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.ack.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }

  depends_on = [time_sleep.capability_roles]
}

resource "aws_eks_access_policy_association" "kro" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.kro.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }

  depends_on = [time_sleep.capability_roles]
}

resource "aws_eks_capability" "ack" {
  cluster_name              = var.cluster_name
  capability_name           = "ack"
  type                      = "ACK"
  role_arn                  = aws_iam_role.ack.arn
  delete_propagation_policy = "RETAIN"

  # Capabilities can take well over the provider's 20m default to reach ACTIVE.
  timeouts {
    create = "45m"
    update = "45m"
    delete = "45m"
  }

  depends_on = [aws_eks_access_policy_association.ack]
}

resource "aws_eks_capability" "kro" {
  cluster_name              = var.cluster_name
  capability_name           = "kro"
  type                      = "KRO"
  role_arn                  = aws_iam_role.kro.arn
  delete_propagation_policy = "RETAIN"

  timeouts {
    create = "45m"
    update = "45m"
    delete = "45m"
  }

  depends_on = [aws_eks_access_policy_association.kro]
}
