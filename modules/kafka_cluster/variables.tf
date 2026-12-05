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
