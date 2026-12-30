variable "name_prefix" {
  description = "Prefix for the database and related resource names."
  type        = string
}

variable "vpc_id" {
  description = "VPC that hosts the database."
  type        = string
}

variable "db_subnet_ids" {
  description = "Private subnets for the DB subnet group. Requires at least two AZs."
  type        = list(string)
}

variable "allowed_security_group_ids" {
  description = "Security groups allowed to connect on 5432, keyed by a static name. Keys must be known at plan time; values may be unknown."
  type        = map(string)
}

variable "engine_version" {
  description = "PostgreSQL major version. RDS applies the latest minor version."
  type        = string
  default     = "16"
}

variable "instance_class" {
  description = "RDS instance class. db.t4g.micro is the lowest-cost option."
  type        = string
  default     = "db.t4g.micro"
}

variable "db_name" {
  description = "Initial database name. Migrations create the schema inside it."
  type        = string
  default     = "capability"
}

variable "master_username" {
  description = "Master user name. Applications should connect with a lower-privilege role."
  type        = string
  default     = "capability_admin"
}

variable "allocated_storage" {
  description = "Initial storage in GiB."
  type        = number
  default     = 20
}

variable "max_allocated_storage" {
  description = "Storage autoscaling ceiling in GiB. Caps cost growth."
  type        = number
  default     = 100
}

variable "multi_az" {
  description = "Run a standby in a second AZ. Off by default because it doubles the instance cost."
  type        = bool
  default     = false
}

variable "backup_retention_period" {
  description = "Days to keep automated backups."
  type        = number
  default     = 7
}

variable "deletion_protection" {
  description = "Block deletion of the database. Off so the destroy workflow can remove it."
  type        = bool
  default     = false
}

variable "skip_final_snapshot" {
  description = "Skip the final snapshot on destroy. Keep false outside disposable environments."
  type        = bool
  default     = false
}
