# ******************************************************
#  Networking
# ******************************************************
output "vpc_id" {
  description = "ID of the created VPC."
  value       = module.coprocessor.vpc_id
}

output "private_subnet_ids" {
  description = "Private subnet IDs."
  value       = module.coprocessor.private_subnet_ids
}

# ******************************************************
#  EKS
# ******************************************************
output "eks_cluster_name" {
  description = "EKS cluster name."
  value       = module.coprocessor.eks_cluster_name
}

output "eks_cluster_endpoint" {
  description = "EKS cluster API endpoint."
  value       = module.coprocessor.eks_cluster_endpoint
}

output "eks_oidc_provider_arn" {
  description = "OIDC provider ARN for IRSA."
  value       = module.coprocessor.eks_oidc_provider_arn
}

output "eks_karpenter_iam_role_arn" {
  description = "IAM role ARN for the Karpenter controller."
  value       = module.coprocessor.eks_karpenter_iam_role_arn
}

output "eks_karpenter_node_iam_role_arn" {
  description = "IAM role ARN for Karpenter-managed nodes."
  value       = module.coprocessor.eks_karpenter_node_iam_role_arn
}

output "eks_karpenter_queue_name" {
  description = "SQS queue name for Karpenter interruption handling."
  value       = module.coprocessor.eks_karpenter_queue_name
}

# ******************************************************
#  RDS
# ******************************************************
output "rds_db_instance_endpoint" {
  description = "RDS connection endpoint (host:port)."
  value       = module.coprocessor.rds_db_instance_endpoint
}

output "rds_db_instance_identifier" {
  description = "RDS instance identifier."
  value       = module.coprocessor.rds_db_instance_identifier
}

output "rds_master_secret_arn" {
  description = "ARN of the Secrets Manager secret containing the RDS master user password."
  value       = module.coprocessor.rds_master_secret_arn
}

output "listener_rds_address" {
  description = "Native Listener RDS hostname for TLS verification."
  value       = module.coprocessor.listener_rds_db_instance_address
}

output "listener_rds_port" {
  description = "Listener database port."
  value       = module.coprocessor.listener_rds_db_instance_port
}

# ******************************************************
#  ElastiCache
# ******************************************************
output "elasticache_primary_endpoint" {
  description = "ElastiCache primary endpoint address."
  value       = module.coprocessor.elasticache_primary_endpoint_address
}

output "elasticache_reader_endpoint" {
  description = "ElastiCache reader endpoint address."
  value       = module.coprocessor.elasticache_reader_endpoint_address
}

output "elasticache_port" {
  description = "ElastiCache port."
  value       = module.coprocessor.elasticache_port
}

output "elasticache_connection_scheme" {
  description = "ElastiCache connection URI scheme."
  value       = module.coprocessor.elasticache_connection_scheme
}

# ******************************************************
#  S3
# ******************************************************
output "s3_bucket_names" {
  description = "Map of logical bucket key to bucket name."
  value       = module.coprocessor.s3_bucket_names
}

output "s3_bucket_arns" {
  description = "Map of logical bucket key to bucket ARN."
  value       = module.coprocessor.s3_bucket_arns
}

output "s3_cloudfront_domain_names" {
  description = "Map of logical bucket key to CloudFront distribution hostname (e.g. d1234abcd.cloudfront.net)."
  value       = module.coprocessor.s3_cloudfront_domain_names
}

# ******************************************************
#  KMS
# ******************************************************
output "kms_key_id" {
  description = "KMS key ID of the coprocessor keypair."
  value       = module.coprocessor.kms_key_id
}

output "kms_key_arn" {
  description = "KMS key ARN of the coprocessor keypair."
  value       = module.coprocessor.kms_key_arn
}

output "kms_alias_name" {
  description = "KMS alias name for the coprocessor keypair."
  value       = module.coprocessor.kms_alias_name
}

output "kms_alias_arn" {
  description = "KMS alias ARN for the coprocessor keypair."
  value       = module.coprocessor.kms_alias_arn
}
