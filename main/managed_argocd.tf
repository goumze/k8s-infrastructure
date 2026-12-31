locals {
  managed_argocd_namespace = "argocd-managed"
  root_chart_path          = "${path.module}/../modules/gitops/root"
  root_chart_hash          = sha256(join("", [for f in sort(tolist(fileset(local.root_chart_path, "**"))) : filesha256("${local.root_chart_path}/${f}")]))
}

# IAM Identity Center provides the SSO admin group mapped to the Argo CD capability.
module "identity_center" {
  source = "../modules/identity_center"

  region = var.aws_region
  admin  = var.argocd_identity_admin
}

data "aws_iam_policy_document" "managed_argocd_assume_role" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["capabilities.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "managed_argocd" {
  name               = "${module.eks_cluster.cluster_name}-argocd-capability"
  assume_role_policy = data.aws_iam_policy_document.managed_argocd_assume_role.json
}

resource "time_sleep" "managed_argocd_role" {
  create_duration = "30s"
  depends_on      = [aws_iam_role.managed_argocd]
}

resource "kubectl_manifest" "managed_argocd_namespace" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Namespace"
    metadata   = { name = local.managed_argocd_namespace }
  })
}

resource "aws_eks_capability" "managed_argocd" {
  cluster_name              = module.eks_cluster.cluster_name
  capability_name           = "argocd"
  type                      = "ARGOCD"
  role_arn                  = aws_iam_role.managed_argocd.arn
  delete_propagation_policy = "RETAIN"

  configuration {
    argo_cd {
      namespace = local.managed_argocd_namespace
      aws_idc {
        idc_instance_arn = module.identity_center.instance_arn
        idc_region       = var.aws_region
      }
      rbac_role_mapping {
        role = "ADMIN"
        identity {
          id   = module.identity_center.admin_group_id
          type = "SSO_GROUP"
        }
      }
    }
  }

  depends_on = [
    module.identity_center,
    time_sleep.managed_argocd_role,
    kubectl_manifest.managed_argocd_namespace,
  ]
}

resource "aws_eks_access_policy_association" "managed_argocd" {
  cluster_name  = module.eks_cluster.cluster_name
  principal_arn = aws_iam_role.managed_argocd.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_capability.managed_argocd]
}

resource "kubectl_manifest" "managed_argocd_cluster" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "Secret"
    metadata = {
      name      = "local-cluster"
      namespace = local.managed_argocd_namespace
      labels    = { "argocd.argoproj.io/secret-type" = "cluster" }
    }
    type = "Opaque"
    stringData = {
      name    = "local-cluster"
      server  = module.eks_cluster.cluster_arn
      project = "default"
    }
  })

  depends_on = [aws_eks_capability.managed_argocd, aws_eks_access_policy_association.managed_argocd]
}

resource "helm_release" "managed_root_apps" {
  name      = "platform-root-managed"
  chart     = local.root_chart_path
  namespace = local.managed_argocd_namespace
  timeout   = 900
  values = [yamlencode({
    chartContentHash  = local.root_chart_hash
    basePath          = "modules/gitops"
    destinationServer = module.eks_cluster.cluster_arn
    gitOpsRepo = {
      url    = "https://github.com/goumze/k8s-infrastructure"
      branch = "feature/fictional_bank"
    }
    fictionalBank = {
      region              = var.aws_region
      accountId           = data.aws_caller_identity.current.account_id
      ecrRegistry         = "${data.aws_caller_identity.current.account_id}.dkr.ecr.${var.aws_region}.amazonaws.com"
      ecrRepository       = "fictional-bank"
      imageTag            = var.agent_image_tag
      namespace           = "fictional-bank"
      agentcoreRoleArns   = module.agentcore_iam.role_arns
      piiGuardrailId      = module.pii_guardrail.guardrail_id
      piiGuardrailVersion = module.pii_guardrail.guardrail_version
      piiRoleArn          = module.pii_guardrail.role_arn
      capabilityRoleArn   = module.capability_apps.role_arn
      dbHost              = module.capability_db.endpoint
      dbPort              = tostring(module.capability_db.port)
      dbName              = module.capability_db.db_name
      dbSecretArn         = module.capability_db.master_user_secret_arn
    }
  })]

  depends_on = [kubectl_manifest.managed_argocd_cluster]
}

output "managed_argocd_server_url" {
  description = "AWS-managed Argo CD server URL after enabling the capability."
  value       = try(aws_eks_capability.managed_argocd.configuration[0].argo_cd[0].server_url, null)
}
