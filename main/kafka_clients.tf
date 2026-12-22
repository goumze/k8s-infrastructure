locals {
  uber_lite_namespace = "uber-lite"
}

# Terraform creates the namespace and ServiceAccounts so the Pod Identity
# associations exist before Argo CD syncs the workloads. Argo CD's
# CreateNamespace=true tolerates the existing namespace.
resource "kubectl_manifest" "uber_lite_namespace" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Namespace"
    metadata   = { name = local.uber_lite_namespace }
  })
}

resource "kubectl_manifest" "kafka_client_service_account" {
  for_each = module.kafka_cluster.kafka_client_role_arns

  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "ServiceAccount"
    metadata = {
      name      = each.key
      namespace = local.uber_lite_namespace
    }
  })

  depends_on = [kubectl_manifest.uber_lite_namespace]
}

# Binds each ServiceAccount to its MSK role. Pods using the ServiceAccount get
# credentials from the Pod Identity agent that Auto Mode provides on each node.
resource "aws_eks_pod_identity_association" "kafka_client" {
  for_each = module.kafka_cluster.kafka_client_role_arns

  cluster_name    = module.eks_cluster.cluster_name
  namespace       = local.uber_lite_namespace
  service_account = each.key
  role_arn        = each.value

  depends_on = [kubectl_manifest.kafka_client_service_account]
}
