variable "cluster_name" {
  type    = string
  default = "k8s-msk-cluster"
}

variable "kafka_version" {
  description = "Kafka version with the .kraft suffix, which runs the cluster in KRaft mode."
  type        = string
  default     = "3.9.x.kraft"
}

variable "broker_count" {
  description = "Total number of brokers. Must be a multiple of the number of subnets (AZs)."
  type        = number
  default     = 3
}

variable "instance_type" {
  type    = string
  default = "kafka.m5.large"
}

variable "ebs_volume_size_gb" {
  type    = number
  default = 100
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "One private subnet per availability zone."
  type        = list(string)
}

variable "client_security_group_id" {
  description = "Security group of workloads allowed to reach brokers on port 9098."
  type        = string
}

variable "oidc_provider_arn" {
  description = "EKS OIDC provider ARN, used as the trust principal for pod IRSA roles."
  type        = string
}

variable "oidc_issuer_url" {
  description = "EKS OIDC issuer URL (https://...), used for the IRSA sub/aud conditions."
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace the application pods run in."
  type        = string
  default     = "uber-lite"
}

variable "kafka_clients" {
  description = "Pod ServiceAccounts that need MSK IAM access, keyed by ServiceAccount name. Each gets its own IRSA role."
  type = map(object({
    produce_topics  = optional(list(string), [])
    consume_topics  = optional(list(string), [])
    consumer_groups = optional(list(string), [])
  }))
  default = {
    "driver-simulator-service" = {
      produce_topics = ["driver-locations"]
    }
    "matching-engine-service" = {
      consume_topics  = ["driver-locations", "rider-requests"]
      produce_topics  = ["match-results", "uber-lite-matching-driver-store-changelog"]
      consumer_groups = ["uber-lite-matching"]
    }
    "websocket-edge-service" = {
      produce_topics  = ["driver-locations", "rider-requests"]
      consume_topics  = ["match-results"]
      consumer_groups = ["uber-lite-websocket-edge"]
    }
  }
}

variable "topics" {
  description = "Kafka topics to create on MSK, keyed by topic name. Each entry creates one module.kafka_topic instance."
  type = map(object({
    partitions         = number
    replication_factor = optional(number, 3)
    config             = optional(map(string), {})
  }))
  default = {
    # Driver locations are partitioned by H3 res-3 cell. The changelog must
    # have the same partition count as its source topic for Kafka Streams.
    "driver-locations" = {
      partitions = 12
      config = {
        "retention.ms" = "3600000" # 1 hour; stale driver locations are not useful
      }
    }
    "rider-requests" = {
      partitions = 6
      config = {
        "retention.ms" = "86400000" # 1 day
      }
    }
    "match-results" = {
      partitions = 6
      config = {
        "retention.ms" = "86400000" # 1 day
      }
    }
    # Kafka Streams changelog named <application.id>-<store>-changelog
    # (application.id "uber-lite-matching", store "driver-store").
    "uber-lite-matching-driver-store-changelog" = {
      partitions = 12
      config = {
        "cleanup.policy" = "compact"
      }
    }
  }
}
