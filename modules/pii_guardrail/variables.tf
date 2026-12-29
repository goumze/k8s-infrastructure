variable "name_prefix" {
  description = "Prefix for the guardrail and IAM role names."
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the EKS IAM OIDC provider used for IRSA."
  type        = string
}

variable "oidc_issuer_url" {
  description = "EKS OIDC issuer URL (https://...), used in the IRSA trust conditions."
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace of the pii-redaction ServiceAccount."
  type        = string
}

variable "service_account_name" {
  description = "Kubernetes ServiceAccount name allowed to assume the role."
  type        = string
  default     = "pii-redaction"
}

variable "blocked_pii_types" {
  description = "Bedrock PII entity types that block the request or response."
  type        = list(string)
  default = [
    "AWS_ACCESS_KEY",
    "AWS_SECRET_KEY",
    "PASSWORD",
    "PIN",
    "CREDIT_DEBIT_CARD_CVV",
  ]
}

variable "anonymized_pii_types" {
  description = "Bedrock PII entity types that are masked in the text."
  type        = list(string)
  default = [
    "ADDRESS",
    "AGE",
    "NAME",
    "EMAIL",
    "PHONE",
    "USERNAME",
    "DRIVER_ID",
    "IP_ADDRESS",
    "CREDIT_DEBIT_CARD_NUMBER",
    "CREDIT_DEBIT_CARD_EXPIRY",
    "INTERNATIONAL_BANK_ACCOUNT_NUMBER",
    "US_BANK_ACCOUNT_NUMBER",
    "US_PASSPORT_NUMBER",
    "US_SOCIAL_SECURITY_NUMBER",
  ]
}
