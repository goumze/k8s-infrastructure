data "aws_caller_identity" "current" {}

locals {
  name_prefix        = "fictional-bank"
  ecr_repository     = "fictional-bank"
  ecr_repository_arn = "arn:aws:ecr:${var.aws_region}:${data.aws_caller_identity.current.account_id}:repository/${local.ecr_repository}"
}

# Execution roles for AgentCore runtimes, memory, browser and gateway.
module "agentcore_iam" {
  source = "../modules/agentcore_iam"

  name_prefix        = local.name_prefix
  aws_region         = var.aws_region
  ecr_repository_arn = local.ecr_repository_arn
}

# ACK and KRO capabilities reconcile AgentCore resources declared in GitOps.
module "eks_capabilities" {
  source = "../modules/eks_capabilities"

  cluster_name        = module.eks_cluster.cluster_name
  agentcore_role_arns = values(module.agentcore_iam.role_arns)
}
