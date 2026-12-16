locals {
  uber_lite_namespace = "uber-lite"
}

# Terraform creates the namespace and ServiceAccounts so IRSA is in place before
# Argo CD syncs the workloads. Argo CD's CreateNamespace=true tolerates the existing namespace.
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
      annotations = {
        "eks.amazonaws.com/role-arn" = each.value
      }
    }
  })

  depends_on = [kubectl_manifest.uber_lite_namespace]
}
