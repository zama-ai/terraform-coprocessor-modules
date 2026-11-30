# ******************************************************
#  Networking
# ******************************************************
output "vpc_id" {
  description = "The ID of the VPC."
  value       = local.vpc_id
}

output "private_subnet_ids" {
  description = "List of private subnet IDs."
  value       = local.private_subnet_ids
}

output "additional_subnet_ids" {
  description = "List of additional subnet IDs."
  value       = local.additional_subnet_ids
}

# ******************************************************
#  EKS
# ******************************************************
output "eks_cluster_name" {
  description = "The EKS cluster name."
  value       = one(module.eks[*].cluster_name)
}

output "eks_cluster_endpoint" {
  description = "The EKS cluster API endpoint."
  value       = one(module.eks[*].cluster_endpoint)
}

output "eks_cluster_certificate_authority_data" {
  description = "Base64-encoded certificate authority data for the EKS cluster."
  value       = one(module.eks[*].cluster_certificate_authority_data)
}

output "eks_oidc_provider_arn" {
  description = "The ARN of the OIDC provider for IRSA."
  value       = one(module.eks[*].oidc_provider_arn)
}

output "eks_karpenter_iam_role_arn" {
  description = "IAM role ARN for the Karpenter controller."
  value       = one(module.eks[*].karpenter_iam_role_arn)
}

output "eks_karpenter_node_iam_role_arn" {
  description = "IAM role ARN for Karpenter-managed nodes."
  value       = one(module.eks[*].karpenter_node_iam_role_arn)
}

output "eks_karpenter_queue_name" {
  description = "SQS queue name for Karpenter interruption handling."
  value       = one(module.eks[*].karpenter_queue_name)
}

# ******************************************************
#  RDS
# ******************************************************
output "rds_db_instance_endpoint" {
  description = "The RDS instance connection endpoint (host:port)."
  value       = module.rds.db_instance_endpoint
}

output "rds_db_instance_address" {
  description = "The RDS instance hostname (without port)."
  value       = module.rds.db_instance_address
}

output "rds_db_instance_arn" {
  description = "The ARN of the RDS instance."
  value       = module.rds.db_instance_arn
}

output "rds_client_security_group_id" {
  description = "ID of the rds-client SG attached to pods (via SecurityGroupPolicy) that need DB access."
  value       = module.rds.rds_client_security_group_id
}

output "rds_server_security_group_id" {
  description = "ID of the rds-server SG attached to the RDS instance."
  value       = module.rds.rds_server_security_group_id
}

output "rds_db_instance_identifier" {
  description = "The identifier of the RDS instance."
  value       = module.rds.db_instance_identifier
}

output "rds_db_instance_port" {
  description = "The port the RDS instance is listening on."
  value       = module.rds.db_instance_port
}

output "rds_master_secret_arn" {
  description = "ARN of the Secrets Manager secret containing the RDS master user password. Null when manage_master_user_password = false or rds.enabled = false."
  value       = module.rds.rds_master_secret_arn
}

# ******************************************************
#  Listener RDS
# ******************************************************
output "listener_rds_db_instance_endpoint" {
  description = "The listener RDS instance connection endpoint (host:port). Null when listener_rds.enabled = false."
  value       = module.listener_rds.db_instance_endpoint
}

output "listener_rds_db_instance_address" {
  description = "The listener RDS instance hostname (without port). Null when listener_rds.enabled = false."
  value       = module.listener_rds.db_instance_address
}

output "listener_rds_db_instance_arn" {
  description = "The ARN of the listener RDS instance. Null when listener_rds.enabled = false."
  value       = module.listener_rds.db_instance_arn
}

output "listener_rds_db_instance_identifier" {
  description = "The identifier of the listener RDS instance. Null when listener_rds.enabled = false."
  value       = module.listener_rds.db_instance_identifier
}

output "listener_rds_db_instance_port" {
  description = "The port the listener RDS instance is listening on. Null when listener_rds.enabled = false."
  value       = module.listener_rds.db_instance_port
}

output "listener_rds_client_security_group_id" {
  description = "ID of the client SG used to reach the listener RDS instance. Equals rds_client_security_group_id whenever the coprocessor RDS is also enabled, since the listener reuses it."
  value       = module.listener_rds.rds_client_security_group_id
}

output "listener_rds_server_security_group_id" {
  description = "ID of the SG attached to the listener RDS instance. Null when listener_rds.enabled = false."
  value       = module.listener_rds.rds_server_security_group_id
}

output "listener_rds_master_secret_arn" {
  description = "ARN of the Secrets Manager secret containing the listener RDS master user password. Null when manage_master_user_password = false or listener_rds.enabled = false."
  value       = module.listener_rds.rds_master_secret_arn
}

# ******************************************************
#  ElastiCache
# ******************************************************
output "elasticache_replication_group_id" {
  description = "The ID of the ElastiCache replication group."
  value       = module.elasticache.replication_group_id
}

output "elasticache_replication_group_arn" {
  description = "The ARN of the ElastiCache replication group."
  value       = module.elasticache.replication_group_arn
}

output "elasticache_primary_endpoint_address" {
  description = "The primary endpoint address of the ElastiCache replication group."
  value       = module.elasticache.primary_endpoint_address
}

output "elasticache_reader_endpoint_address" {
  description = "The reader endpoint address of the ElastiCache replication group."
  value       = module.elasticache.reader_endpoint_address
}

output "elasticache_port" {
  description = "The port the ElastiCache replication group is listening on."
  value       = module.elasticache.port
}

output "elasticache_connection_scheme" {
  description = "ElastiCache connection URI scheme: rediss when transit encryption is enabled, otherwise redis."
  value       = module.elasticache.connection_scheme
}

output "elasticache_security_group_id" {
  description = "The ID of the ElastiCache security group."
  value       = module.elasticache.security_group_id
}

# ******************************************************
#  S3
# ******************************************************
output "s3_bucket_names" {
  description = "Map of logical bucket key to bucket name."
  value       = module.s3.bucket_names
}

output "s3_bucket_arns" {
  description = "Map of logical bucket key to bucket ARN."
  value       = module.s3.bucket_arns
}

output "s3_cloudfront_domain_names" {
  description = "Map of logical bucket key to CloudFront distribution domain name."
  value       = module.s3.cloudfront_domain_names
}

output "s3_cloudfront_distribution_ids" {
  description = "Map of logical bucket key to CloudFront distribution ID."
  value       = module.s3.cloudfront_distribution_ids
}

# ******************************************************
#  KMS
# ******************************************************
output "kms_key_id" {
  description = "KMS key ID of the coprocessor keypair. Null when kms.enabled = false."
  value       = module.kms.key_id
}

output "kms_key_arn" {
  description = "KMS key ARN of the coprocessor keypair. Null when kms.enabled = false."
  value       = module.kms.key_arn
}

output "kms_alias_name" {
  description = "KMS alias name. Null when kms.enabled = false."
  value       = module.kms.alias_name
}

output "kms_alias_arn" {
  description = "KMS alias ARN. Null when kms.enabled = false."
  value       = module.kms.alias_arn
}

output "elasticache_k8s_service_fqdns" {
  description = "In-cluster DNS names of the ElastiCache ExternalName Services, keyed by namespace. Empty map when elasticache.k8s_service.enabled = false."
  value       = module.elasticache.k8s_service_fqdns
}

output "elasticache_iam_user_name" {
  description = "Name of the IAM-authenticated ElastiCache user. Clients pass this as the username alongside a token minted from their IAM role. Null when elasticache.iam_auth.enabled = false."
  value       = module.elasticache.iam_user_name
}

output "elasticache_iam_user_arn" {
  description = "ARN of the IAM-authenticated ElastiCache user, for elasticache:Connect grants outside this stack. Null when elasticache.iam_auth.enabled = false."
  value       = module.elasticache.iam_user_arn
}

output "elasticache_iam_user_group_id" {
  description = "ID of the ElastiCache user group attached to the replication group, whether created here or reused. Null when elasticache.iam_auth.enabled = false."
  value       = module.elasticache.iam_user_group_id
}
