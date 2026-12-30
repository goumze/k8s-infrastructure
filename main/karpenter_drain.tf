# Destroy-time cleanup of Karpenter EC2 workers. Terraform destroys this resource
# after the Spot NodePool (which depends on it) and before the EKS cluster
# (which it depends on), so the NodeClaims are removed while Karpenter still runs.
resource "terraform_data" "karpenter_drain" {
  input = {
    cluster_name = module.eks_cluster.cluster_name
    region       = var.aws_region
  }

  depends_on = [module.eks_cluster]

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    command     = "bash ${path.module}/scripts/drain-karpenter-nodes.sh"
    environment = {
      CLUSTER_NAME = self.input.cluster_name
      AWS_REGION   = self.input.region
    }
  }
}
