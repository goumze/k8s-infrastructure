# Capability database network access. The RDS instance is created by ACK through the CapabilityDatabase RGD.
module "capability_db_network" {
  source = "../modules/capability_db_network"

  name_prefix = "fictional-bank"
  vpc_id      = module.network.vpc_id

  # Keys are static so for_each can be planned; values may be unknown until apply.
  # Auto Mode pods use the EKS-managed cluster security group, not the custom one.
  allowed_security_group_ids = {
    eks_managed_cluster = module.eks_cluster.cluster_managed_security_group_id
    custom_cluster      = module.network.cluster_security_group_id
    custom_node         = module.network.node_security_group_id
  }
}

# Master user password for the capability database. RDS PostgreSQL rejects "/", "@", '"' and spaces.
resource "random_password" "capability_db_master" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

resource "kubectl_manifest" "capability_db_namespace" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Namespace"
    metadata   = { name = "fictional-bank" }
  })
}

# Read by ACK through DBInstance.spec.masterUserPassword (name and key must match the RGD defaults).
# The value is kept in Terraform state, so the state backend must be encrypted and access-restricted.
resource "kubectl_manifest" "capability_db_master_secret" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Secret"
    metadata = {
      name      = "capability-db-master"
      namespace = "fictional-bank"
    }
    type = "Opaque"
    data = {
      password = base64encode(random_password.capability_db_master.result)
    }
  })
  sensitive_fields = ["data"]

  depends_on = [kubectl_manifest.capability_db_namespace]
}

# Destroy-time removal of the RDS instance. Terraform destroys this resource before the Argo CD root release
# (the release depends on the cluster, this resource depends on the release), so Argo CD is still running.
# The script deletes the two capability database Applications; their finalizers delete the CapabilityDatabase,
# and ACK deletes the RDS instance.
resource "terraform_data" "capability_db_teardown" {
  input = {
    cluster_name = module.eks_cluster.cluster_name
    region       = var.aws_region
    argo_ns      = local.managed_argocd_namespace
  }

  depends_on = [aws_eks_capability.managed_argocd, module.eks_cluster, helm_release.managed_root_apps]

  provisioner "local-exec" {
    when        = destroy
    interpreter = ["bash", "-c"]
    command     = "bash ${path.module}/scripts/destroy-capability-db.sh"
    environment = {
      CLUSTER_NAME   = self.input.cluster_name
      AWS_REGION     = self.input.region
      ARGO_NAMESPACE = self.input.argo_ns
      APP_NAMESPACE  = "fictional-bank"
    }
  }
}
