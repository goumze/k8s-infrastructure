# ============================================================================
# EKS ACCESS
# ============================================================================

# Optional CI principal with cluster admin, used by Terraform/CI to reach the
# API (authentication_mode = API, so access entries are the only path in).
resource "aws_eks_access_entry" "ci" {
  count = var.ci_principal_arn == null ? 0 : 1

  cluster_name  = aws_eks_cluster.main.name
  principal_arn = var.ci_principal_arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "ci" {
  count = var.ci_principal_arn == null ? 0 : 1

  cluster_name  = aws_eks_cluster.main.name
  principal_arn = var.ci_principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.ci]
}
