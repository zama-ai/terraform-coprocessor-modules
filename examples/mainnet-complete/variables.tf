variable "partner_name" {
  description = "Partner identifier — used as a name prefix across all resources."
  type        = string
}

variable "environment" {
  description = "Deployment environment (e.g. testnet, mainnet)."
  type        = string
}

variable "aws_region" {
  description = "AWS region where resources will be deployed."
  type        = string
}

variable "default_tags" {
  description = "Tags applied to all resources."
  type        = map(string)
  default     = {}
}

# Complex configuration objects use type = any here to avoid duplicating the full
# type definitions from the root module. Validation is enforced by the module itself.

variable "networking" {
  description = "VPC and subnet configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = true }
}

variable "eks" {
  description = "EKS cluster configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = true }
}

variable "rds" {
  description = "RDS instance configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = true }
}

variable "listener_rds" {
  description = "Dedicated listener RDS instance configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = false }
}

variable "listener_broker_token" {
  description = "Static AUTH token for the draft Listener stack. Inject securely; Terraform retains it in state."
  type        = string
  sensitive   = true
  default     = null

  validation {
    condition = !(try(var.listener_rds.enabled, false) && try(var.elasticache.enabled, false)) || (
      try(var.elasticache.transit_encryption_enabled, true) &&
      try(length(trimspace(var.listener_broker_token != null ? var.listener_broker_token : var.elasticache.auth_token)) >= 16, false)
    )
    error_message = "The Listener broker requires TLS and a non-empty AUTH token of at least 16 characters."
  }
}

variable "elasticache" {
  description = "ElastiCache (Valkey/Redis) configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = false }
}

variable "s3" {
  description = "S3 bucket configuration. See root module variables.tf for full schema."
  type        = any
  default     = { buckets = {} }
}

variable "kms" {
  description = "KMS coprocessor keypair configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = false }
}

variable "k8s_coprocessor_deps" {
  description = "Kubernetes coprocessor resource configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = false }
}

variable "k8s_system_charts" {
  description = "Kubernetes system-level application configuration. See root module variables.tf for full schema."
  type        = any
  default     = { enabled = false }
}
