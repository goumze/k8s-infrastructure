# IRSA role for the six capability Flask services. Reads the RDS master secret.
module "capability_apps" {
  source = "../modules/capability_apps"

  name_prefix          = "fictional-bank"
  oidc_provider_arn    = module.eks_cluster.oidc_provider_arn
  oidc_issuer_url      = module.eks_cluster.oidc_issuer_url
  namespace            = "fictional-bank"
  service_account_name = "capability"
  db_secret_arn        = module.capability_db.master_user_secret_arn
}
