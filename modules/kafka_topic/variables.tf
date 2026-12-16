variable "name" {
  description = "Topic name."
  type        = string
}

variable "partitions" {
  type = number
}

variable "replication_factor" {
  description = "Number of replicas per partition. Use 3 for the 3-broker MSK cluster."
  type        = number
}

variable "config" {
  description = "Topic-level Kafka configs, for example retention.ms or cleanup.policy."
  type        = map(string)
  default     = {}
}
