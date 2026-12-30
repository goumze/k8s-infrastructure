# Capability database (single-AZ RDS PostgreSQL). Master credentials are managed by RDS in Secrets Manager.
module "capability_db" {
  source = "../modules/capability_db"

  name_prefix   = "fictional-bank"
  vpc_id        = module.network.vpc_id
  db_subnet_ids = module.network.db_subnet_ids

  # Keys are static so for_each can be planned; values may be unknown until apply.
  # Auto Mode pods use the EKS-managed cluster security group, not the custom one.
  allowed_security_group_ids = {
    eks_managed_cluster = module.eks_cluster.cluster_managed_security_group_id
    custom_cluster      = module.network.cluster_security_group_id
    custom_node         = module.network.node_security_group_id
  }
}
