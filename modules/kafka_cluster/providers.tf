terraform {
  required_providers {
    kafka = {
      source = "Mongey/kafka"
    }
  }
}

# Topic management talks to the brokers directly, so it needs network access to
# port 9098 from wherever Terraform runs. See the Kafka topics note in
# UBER_LITE_APPROACH.md.
provider "kafka" {
  bootstrap_servers = split(",", aws_msk_cluster.main.bootstrap_brokers_sasl_iam)
  tls_enabled       = true
  sasl_mechanism    = "aws-iam"
  sasl_aws_region   = data.aws_region.current.region
}
