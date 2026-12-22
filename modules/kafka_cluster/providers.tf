terraform {
  required_providers {
    kafka = {
      source = "Mongey/kafka"
    }
  }
}

# Topic management talks to the brokers over their public endpoints, because the
# GitHub Actions runner is outside the VPC. See UBER_LITE_APPROACH.md.
provider "kafka" {
  bootstrap_servers = split(",", aws_msk_cluster.main.bootstrap_brokers_public_sasl_iam)
  tls_enabled       = true
  sasl_mechanism    = "aws-iam"
  sasl_aws_region   = data.aws_region.current.region
  # Seconds. Public broker connections from the runner need more than the default.
  timeout = 60
}
