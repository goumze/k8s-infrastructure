module "iam" {
  source     = "../modules/iam"
  depends_on = [module.identity_center]
}

module "network" {
  source     = "../modules/network"
  depends_on = [module.iam]
}

module "cluster" {
  source = "../modules/cluster"

  cluster_version               = var.cluster_version
  bootstrap_self_managed_addons = var.bootstrap_self_managed_addons
  cluster_role_arn              = module.iam.cluster_role_arn
  node_role_arn                 = module.iam.node_role_arn
  subnet_ids                    = module.network.public_subnet_ids
  cluster_security_group_id     = module.network.cluster_security_group_id
  ci_principal_arn              = var.ci_principal_arn

  depends_on = [module.iam, module.network]
}

module "kafka_cluster" {
  source = "../modules/kafka_cluster"

  vpc_id                   = module.network.vpc_id
  subnet_ids               = module.network.msk_subnet_ids
  client_security_group_id = module.network.node_security_group_id
  oidc_provider_arn        = module.cluster.oidc_provider_arn
  oidc_issuer_url          = module.cluster.oidc_issuer_url

  depends_on = [module.network, module.cluster]
}

module "ecr" {
  source = "../modules/ecr"

  repository_names = [
    "driver-simulator-service",
    "matching-engine-service",
    "websocket-edge-service",
  ]
  force_delete = true
}
