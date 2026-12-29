# Bedrock guardrail that redacts PII for the pii-redaction blue service, plus its IRSA role.
module "pii_guardrail" {
  source = "../modules/pii_guardrail"

  name_prefix          = "fictional-bank"
  oidc_provider_arn    = module.eks_cluster.oidc_provider_arn
  oidc_issuer_url      = module.eks_cluster.oidc_issuer_url
  namespace            = "fictional-bank"
  service_account_name = "pii-redaction"
}
