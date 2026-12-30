# Capability database (RDS PostgreSQL) for the grey capability apps.
data "aws_eks_cluster" "this" {
  name       = module.eks_cluster.cluster_name
  depends_on = [module.eks_cluster]
}

module "capability_db" {
  source = "../modules/capability_db"

  name_prefix   = "fictional-bank"
  vpc_id        = module.network.vpc_id
  db_subnet_ids = module.network.db_subnet_ids

  # Auto Mode pods use the EKS-managed cluster security group, not the custom one.
  allowed_security_group_ids = [
    data.aws_eks_cluster.this.vpc_config[0].cluster_security_group_id,
    module.network.cluster_security_group_id,
    module.network.node_security_group_id,
  ]
}
