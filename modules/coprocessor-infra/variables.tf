variable "network_environment" {
  description = "Coprocessor network environment that determines region constraints"
  type        = string
  default     = "testnet"
  validation {
    condition     = contains(["testnet", "mainnet"], var.network_environment)
    error_message = "Network environment must be either 'testnet' or 'mainnet'."
  }
}

# Tagging
variable "tags" {
  type        = map(string)
  description = "A map of tags to assign to the resource"
  default = {
    "terraform" = "true"
    "module"    = "coprocessor-infra"
  }
}

variable "cluster_name" {
  type        = string
  description = "The name of the EKS cluster for IRSA configuration"
}


# Kubernetes Namespace Configuration
variable "k8s_coprocessor_namespace" {
  type        = string
  description = "The Kubernetes namespace for coprocessor resources"
  default     = "coprocessor"
}

variable "create_coprocessor_namespace" {
  type        = bool
  description = "Whether to create the Kubernetes namespace"
  default     = true
}

variable "namespace_labels" {
  type        = map(string)
  description = "Additional labels to apply to the namespace"
  default     = {}
}

variable "namespace_annotations" {
  type        = map(string)
  description = "Additional annotations to apply to the namespace"
  default     = {}
}
# Kubernetes Service Account Configuration
variable "k8s_coprocessor_service_account_name" {
  type        = string
  description = "The name of the Kubernetes service account for Coprocessor party"
}

variable "create_service_account" {
  type        = bool
  description = "Whether to create the Kubernetes service account (should be false when using IRSA as IRSA creates it)"
  default     = true
}

variable "service_account_labels" {
  type        = map(string)
  description = "Additional labels to apply to the service account"
  default     = {}
}

variable "service_account_annotations" {
  type        = map(string)
  description = "Additional annotations to apply to the service account (excluding IRSA annotations which are handled automatically)"
  default     = {}
}

variable "coprocessor_role_name" {
  type        = string
  description = "The name of the IAM role for the coprocessor"
  default     = ""
  validation {
    condition     = length(var.coprocessor_role_name) <= 64
    error_message = "Coprocessor role name must be 64 characters or less."
  }
}

# ******************************************************
# tx-sender cross-account IRSA
# ******************************************************
variable "enable_tx_sender_irsa" {
  type        = bool
  description = "Whether to create the tx-sender IRSA role + ServiceAccount that signs with a cross-account KMS key"
  default     = false
}

variable "tx_sender_kms_key_arn" {
  type        = string
  description = "ARN of the cross-account KMS key the tx-sender role is granted Sign/Verify on. Required when enable_tx_sender_irsa is true."
  default     = null
}

variable "tx_sender_role_name" {
  type        = string
  description = "Name of the IAM role for tx-sender. Must match the principal authorized in the cross-account KMS key policy."
  default     = "tx-sender-coprocessor"
}

variable "tx_sender_namespace" {
  type        = string
  description = "Kubernetes namespace of the tx-sender ServiceAccount"
  default     = "gw-blockchain"
}

variable "tx_sender_service_account_name" {
  type        = string
  description = "Name of the tx-sender Kubernetes ServiceAccount"
  default     = "tx-sender"
}

variable "tx_sender_create_service_account" {
  type        = bool
  description = "Whether this module should create the tx-sender ServiceAccount (false if it is managed elsewhere)"
  default     = true
}

# ******************************************************
# sns-worker IRSA
# ******************************************************
variable "enable_sns_worker_irsa" {
  type        = bool
  description = "Whether to create the sns-worker IRSA role + ServiceAccount (coprocessor bucket S3 access, kms:Sign/GetPublicKey on a possibly cross-account KMS key)"
  default     = false
}

variable "sns_worker_kms_key_arn" {
  type        = string
  description = "ARN of the KMS key the sns-worker role is granted Sign/GetPublicKey on. Required when enable_sns_worker_irsa is true."
  default     = null
}

variable "sns_worker_role_name" {
  type        = string
  description = "Name of the IAM role for sns-worker. For a cross-account key, must match the principal authorized in the key policy."
  default     = "sns-worker-coprocessor"
}

variable "sns_worker_namespace" {
  type        = string
  description = "Kubernetes namespace of the sns-worker ServiceAccount"
  default     = "coproc"
}

variable "sns_worker_service_account_name" {
  type        = string
  description = "Name of the sns-worker Kubernetes ServiceAccount"
  default     = "sns-worker"
}

variable "sns_worker_create_service_account" {
  type        = bool
  description = "Whether this module should create the sns-worker ServiceAccount (false if it is managed elsewhere)"
  default     = true
}

# ******************************************************
# S3 bucket
# ******************************************************
variable "bucket_prefix" {
  type        = string
  description = "The prefix for the S3 bucket names"
  default     = "coprocessor-bucket"
}

variable "coprocessor_bucket_cloudfront_distribution_arns" {
  type        = list(string)
  description = "CloudFront distribution ARNs allowed to read coprocessor bucket objects (s3:GetObject via the cloudfront.amazonaws.com service principal, scoped by AWS:SourceArn). Empty adds no statement."
  default     = []
}

# ******************************************************
# RDS instance
# ******************************************************
variable "enable_rds" {
  type        = bool
  description = "Whether to create the RDS instance"
  default     = true
}

variable "rds_prefix" {
  description = "Name organization prefix (e.g., 'zama')."
  type        = string
  default     = "zama"
}

variable "rds_vpc_id" {
  description = "VPC ID hosting the RDS instance."
  type        = string
  default     = null
}

variable "rds_allowed_cidr_blocks" {
  description = "CIDR blocks allowed to reach the database port."
  type        = list(string)
  default     = []
}

variable "rds_engine" {
  type        = string
  description = "Engine name (e.g., postgres, mysql)."
  default     = "postgres"
}

variable "rds_engine_version" {
  type        = string
  description = "Exact engine version string."
  default     = "17.2"
}

variable "rds_instance_class" {
  type        = string
  description = "DB instance class (e.g., db.t4g.medium)."
  default     = "db.t3.micro"
}

variable "rds_allocated_storage" {
  type        = number
  description = "Allocated storage in GiB."
  default     = 20
}

variable "rds_max_allocated_storage" {
  type        = number
  description = "Max autoscaled storage in GiB."
  default     = 1000
}

variable "rds_db_name" {
  type        = string
  default     = "coprocessor"
  description = "Optional initial database name."
}

variable "rds_backup_retention_period" {
  description = "Number of days to retain RDS automated backups (0 to 35)"
  type        = number
  default     = 7
}

variable "rds_apply_immediately" {
  type        = bool
  default     = false
  description = "Apply RDS instance modifications immediately instead of in the next maintenance window. Applies every pending modification, so check the plan first."
}

variable "rds_maintenance_window" {
  description = "Weekly maintenance window for RDS instance (e.g., 'sun:05:00-sun:06:00')"
  type        = string
  default     = null
}

variable "rds_multi_az" {
  description = "Whether to enable Multi-AZ deployment for RDS instance for high availability"
  type        = bool
  default     = false
}

variable "rds_deletion_protection" {
  description = "Whether to enable deletion protection for RDS instance"
  type        = bool
  default     = false
}

variable "rds_db_password" {
  description = "RDS password to be set from inputs (must be longer than 8 chars), will disable RDS automatic SecretManager password"
  type        = string
  default     = null
}

variable "rds_enable_master_password_rotation" {
  description = "Whether to manage the master user password rotation. By default, false on creation, rotation is managed by RDS. There is not currently no way to disable this on initial creation even when set to false. Setting this value to false after previously having been set to true will disable automatic rotation."
  type        = bool
  default     = true
}

variable "rds_master_password_rotation_days" {
  description = "Number of days between automatic scheduled rotations of the secret, default is set to the maximum allowed value of 1000 days"
  type        = number
  default     = 1000
}

variable "rds_monitoring_interval" {
  description = "Enhanced monitoring interval in seconds (0, 1, 5, 10, 15, 30, 60)"
  type        = number
  default     = 0
}

variable "rds_monitoring_role_arn" {
  description = "ARN of IAM role for RDS enhanced monitoring (required if monitoring_interval > 0)"
  type        = string
  default     = null
}

# Parameter group
variable "rds_parameters" {
  description = "List of DB parameter maps for the parameter group."
  type        = list(map(string))
  default = [{
    name  = "rds.force_ssl"
    value = "0"
  }]
}

variable "rds_create_externalname_service" {
  description = "Whether to create a Kubernetes ExternalName service for RDS database access"
  type        = bool
  default     = false
}

variable "rds_externalname_service_name" {
  description = "Name of the Kubernetes ExternalName service for RDS database"
  type        = string
  default     = "coprocessor-db-external"
}

variable "rds_externalname_service_namespace" {
  description = "Kubernetes namespace for the RDS ExternalName service"
  type        = string
  default     = "coprocessor"
}

variable "rds_externalname_service_annotations" {
  description = "Annotations to apply to the Kubernetes ExternalName service for RDS database"
  type        = map(string)
  default     = {}
}

# Optional override for RDS identifier
variable "rds_identifier_override" {
  type        = string
  default     = null
  description = "Explicit DB identifier. If null, a normalized name is derived from prefix+environment+identifier."
}

variable "rds_port" {
  type        = number
  default     = 5432
  description = "Port for the RDS instance"
}

variable "rds_username" {
  type        = string
  default     = "zws"
  description = "Username for the RDS instance"
}

variable "rds_create_monitoring_role" {
  type        = bool
  default     = true
  description = "Whether to create the RDS monitoring role"
}

variable "rds_monitoring_role_name" {
  type        = string
  default     = "rds-monitoring-role"
  description = "Name of the monitoring role to create"
}

# ***************************************
# RDS IAM database authentication
# ***************************************
variable "rds_iam_database_authentication_enabled" {
  type        = bool
  default     = false
  description = "Enable IAM database authentication on the RDS instance. A database user switches to IAM only once it is granted rds_iam in Postgres."
}

variable "rds_iam_db_usernames" {
  type        = list(string)
  default     = []
  description = "Database users that clients may log in as with IAM tokens (rds-db:connect). Empty creates no IAM resources."
}

variable "rds_iam_client_role_name" {
  type        = string
  default     = "coprocessor-db-client"
  description = "Name of the IAM role, and prefix of the connect policy, for clients listed in rds_iam_client_service_accounts."
}

variable "rds_iam_client_service_accounts" {
  type = list(object({
    namespace = string
    name      = string
  }))
  default     = []
  description = "Kubernetes ServiceAccounts trusted by the client role. Use for clients that need no other AWS access."
}

variable "rds_iam_client_create_service_accounts" {
  type        = bool
  default     = true
  description = "Create the ServiceAccounts in rds_iam_client_service_accounts, annotated with the client role."
}

variable "rds_iam_attach_to_tx_sender" {
  type        = bool
  default     = false
  description = "Attach the connect policy to the tx-sender IRSA role (requires enable_tx_sender_irsa)."
}

variable "rds_iam_attach_to_sns_worker" {
  type        = bool
  default     = false
  description = "Attach the connect policy to the sns-worker IRSA role (requires enable_sns_worker_irsa)."
}

variable "rds_master_secret_reader_service_account" {
  type = object({
    namespace = string
    name      = string
  })
  default     = null
  description = "ServiceAccount allowed to read the RDS-managed master secret, for one-off admin Jobs. Created with its IAM role. Null creates nothing."
}

variable "rds_master_secret_reader_role_name" {
  type        = string
  default     = "rds-master-credentials-reader-coprocessor"
  description = "Name of the IAM role and policy for rds_master_secret_reader_service_account."
}
