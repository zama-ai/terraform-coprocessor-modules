variable "partner_name" {
  description = "Partner identifier, used for resource naming."
  type        = string
}

variable "environment" {
  description = "Deployment environment (e.g. testnet, mainnet)."
  type        = string
}

variable "vpc_id" {
  description = "VPC ID to deploy RDS into."
  type        = string
  default     = null
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for the RDS subnet group."
  type        = list(string)
  default     = []
}

variable "private_subnet_cidr_blocks" {
  description = "CIDR blocks of private subnets, added as rds_server SG ingress. Subnet-level fallback for instance types that don't support EKS Security Groups for Pods (e.g. hpc7a)."
  type        = list(string)
  default     = []
}

variable "rds" {
  description = <<-EOT
    RDS instance configuration. Set enabled = false to skip all RDS resources.
  EOT

  type = object({
    enabled = optional(bool, false)

    # Naming
    db_name             = optional(string, null)
    identifier_override = optional(string, null)

    # Engine
    engine         = optional(string, "postgres")
    engine_version = optional(string, "17")

    # Instance
    instance_class        = optional(string, "db.m5.4xlarge")
    allocated_storage     = optional(number, 400)
    max_allocated_storage = optional(number, 1000)
    multi_az              = optional(bool, false)
    port                  = optional(number, 5432)

    # Credentials
    username                            = optional(string, "postgres")
    manage_master_user_password         = optional(bool, true)   # true = Secrets Manager managed (recommended)
    password_wo                         = optional(string, null) # write-only; only used when manage_master_user_password = false
    password_wo_version                 = optional(number, 1)    # increment to rotate a non-managed password
    enable_master_password_rotation     = optional(bool, true)
    master_password_rotation_days       = optional(number, 7)
    iam_database_authentication_enabled = optional(bool, true)

    # Apply instance changes now instead of in the next maintenance window.
    apply_immediately = optional(bool, false)

    # Maintenance & backups
    maintenance_window      = optional(string, "Mon:00:00-Mon:03:00")
    backup_retention_period = optional(number, 30)
    deletion_protection     = optional(bool, true)

    # Monitoring
    monitoring_interval          = optional(number, 60)
    create_monitoring_role       = optional(bool, true)
    monitoring_role_name         = optional(string, null)
    existing_monitoring_role_arn = optional(string, null)

    # Logs
    # Engine logs exported to CloudWatch log groups created by this module.
    # log_connections adds log_connections and log_disconnections to the
    # parameter group; an entry with the same name in `parameters` wins.
    cloudwatch_logs_exports       = optional(list(string), ["postgresql", "upgrade"])
    cloudwatch_log_retention_days = optional(number, 365)
    log_connections               = optional(bool, true)

    # Parameters
    # NOTE: rds.force_ssl = 0 is a temporary workaround for binary issues with
    # SSL connections; remove once resolved.
    parameters = optional(list(object({
      name  = string
      value = string
    })), [{ name = "rds.force_ssl", value = "0" }])

    # Security group
    # Break-glass CIDR ingress on the RDS server SG. Pod-originated traffic
    # should rely on the rds_client SG attached via SecurityGroupPolicy; only
    # use this for one-off bastion / migration access.
    additional_allowed_cidr_blocks = optional(list(string), [])
  })

  default = { enabled = false }
}
