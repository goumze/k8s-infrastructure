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

# ACK RDS controller manages the capability database (DBSubnetGroup, DBInstance). It reads VPC
# details (subnets, security groups) to validate the DBInstance inputs.
data "aws_iam_policy_document" "ack_rds" {
  statement {
    sid       = "RdsCapabilityDatabase"
    actions   = ["rds:*"]
    resources = ["*"]
  }

  statement {
    sid       = "ReadVpcForRds"
    actions   = ["ec2:DescribeSubnets", "ec2:DescribeSecurityGroups", "ec2:DescribeVpcs", "ec2:DescribeAvailabilityZones"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "ack_rds" {
  name   = "rds-capability-database"
  role   = aws_iam_role.ack.id
  policy = data.aws_iam_policy_document.ack_rds.json
}

resource "aws_iam_role_policy" "ack" {
  name   = "agentcore-control-plane"
  role   = aws_iam_role.ack.id
  policy = data.aws_iam_policy_document.ack.json
}

resource "time_sleep" "capability_roles" {
  create_duration = "30s"
  depends_on      = [aws_iam_role_policy.ack, aws_iam_role_policy.ack_rds, aws_iam_role.kro]
}

# Access entries for the capability roles, mirroring the Argo CD capability pattern.
# The capabilities stay CREATING with AccessDenied until their roles are mapped.
resource "aws_eks_access_entry" "ack" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.ack.arn
  type          = "STANDARD"
}

resource "aws_eks_access_entry" "kro" {
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.kro.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "ack" {
  for_each      = toset(["arn:aws:eks::aws:cluster-access-policy/AmazonEKSACKPolicy", "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"])
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.ack.arn
  policy_arn    = each.value
  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.ack]
}

resource "aws_eks_access_policy_association" "kro" {
  for_each      = toset(["arn:aws:eks::aws:cluster-access-policy/AmazonEKSKROPolicy", "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"])
  cluster_name  = var.cluster_name
  principal_arn = aws_iam_role.kro.arn
  policy_arn    = each.value
  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.kro]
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
