variable "name_prefix" {
  description = "Prefix for the security group name."
  type        = string
}

variable "vpc_id" {
  description = "VPC that hosts the database."
  type        = string
}

variable "allowed_security_group_ids" {
  description = "Security groups allowed to connect on 5432, keyed by a static name. Keys must be known at plan time; values may be unknown."
  type        = map(string)
}
