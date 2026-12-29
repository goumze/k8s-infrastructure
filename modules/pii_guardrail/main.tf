locals {
  # IRSA trust conditions key on the issuer host without the scheme.
  oidc_issuer_host = replace(var.oidc_issuer_url, "https://", "")
}

# Credentials are blocked outright; other PII is masked so the request can continue.
resource "aws_bedrock_guardrail" "pii" {
  name                      = "${var.name_prefix}-pii-redaction"
  description               = "Redacts PII before text reaches LLMs."
  blocked_input_messaging   = "Request blocked: it contains credentials or secrets."
  blocked_outputs_messaging = "Response blocked: it contains credentials or secrets."

  sensitive_information_policy_config {
    dynamic "pii_entities_config" {
      for_each = var.blocked_pii_types
      content {
        type           = pii_entities_config.value
        action         = "BLOCK"
        input_enabled  = true
        output_enabled = true
      }
    }

    dynamic "pii_entities_config" {
      for_each = var.anonymized_pii_types
      content {
        type           = pii_entities_config.value
        action         = "ANONYMIZE"
        input_enabled  = true
        output_enabled = true
      }
    }
  }
}

# Guardrail invocations reference a numbered version, not DRAFT.
resource "aws_bedrock_guardrail_version" "pii" {
  guardrail_arn = aws_bedrock_guardrail.pii.guardrail_arn
  description   = "PII redaction policy."
}

data "aws_iam_policy_document" "pii_redaction_assume_role" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:sub"
      values   = ["system:serviceaccount:${var.namespace}:${var.service_account_name}"]
    }
    condition {
      test     = "StringEquals"
      variable = "${local.oidc_issuer_host}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "apply_guardrail" {
  statement {
    sid     = "ApplyPiiGuardrail"
    actions = ["bedrock:ApplyGuardrail"]
    # The unversioned ARN covers DRAFT; the versioned ARN covers the numbered version.
    resources = [
      aws_bedrock_guardrail.pii.guardrail_arn,
      "${aws_bedrock_guardrail.pii.guardrail_arn}:${aws_bedrock_guardrail_version.pii.version}",
    ]
  }
}

resource "aws_iam_role" "pii_redaction" {
  name               = "${var.name_prefix}-pii-redaction"
  assume_role_policy = data.aws_iam_policy_document.pii_redaction_assume_role.json
}

resource "aws_iam_role_policy" "pii_redaction" {
  name   = "apply-guardrail"
  role   = aws_iam_role.pii_redaction.id
  policy = data.aws_iam_policy_document.apply_guardrail.json
}
