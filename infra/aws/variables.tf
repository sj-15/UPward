variable "aws_region" {
  description = "AWS region for the production environment."
  type        = string
}

variable "name" {
  description = "Lowercase resource name prefix."
  type        = string
  default     = "upward-prod"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,19}$", var.name))
    error_message = "name must be 3-20 lowercase letters, numbers, or hyphens and start with a letter."
  }
}

variable "vpc_cidr" {
  description = "IPv4 CIDR range for the production VPC."
  type        = string
  default     = "10.42.0.0/16"
}

variable "postgres_engine_version" {
  description = "Supported Amazon RDS PostgreSQL 16 minor version."
  type        = string
}

variable "db_instance_class" {
  description = "Amazon RDS instance class."
  type        = string
  default     = "db.t4g.small"
}

variable "db_name" {
  description = "Initial PostgreSQL database name."
  type        = string
  default     = "upward"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{2,62}$", var.db_name))
    error_message = "db_name must start with a lowercase letter and contain only lowercase letters, numbers, or underscores."
  }
}

variable "db_username" {
  description = "RDS master username used by the backend."
  type        = string
  default     = "upward_app"

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]{2,15}$", var.db_username))
    error_message = "db_username must start with a lowercase letter and contain only lowercase letters, numbers, or underscores."
  }
}

variable "db_allocated_storage_gib" {
  description = "Initial RDS storage in GiB."
  type        = number
  default     = 20
}

variable "backup_retention_days" {
  description = "RDS automated backup retention, from 1 to 35 days."
  type        = number
  default     = 14

  validation {
    condition     = var.backup_retention_days >= 1 && var.backup_retention_days <= 35
    error_message = "backup_retention_days must be between 1 and 35."
  }
}

variable "google_oauth_client_id" {
  description = "Server OAuth client ID accepted by the backend's Google ID-token verifier."
  type        = string
  sensitive   = true
}

variable "container_image" {
  description = "Existing ECR image URI, including a tag, to deploy to App Runner."
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/.+:[^[:space:]]+$", var.container_image))
    error_message = "container_image must be a tagged image URI from an AWS ECR repository."
  }
}
