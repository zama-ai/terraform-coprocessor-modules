output "replication_group_id" {
  description = "The ID of the ElastiCache replication group."
  value       = var.elasticache.enabled ? module.elasticache[0].replication_group_id : null
}

output "replication_group_arn" {
  description = "The ARN of the ElastiCache replication group."
  value       = var.elasticache.enabled ? module.elasticache[0].replication_group_arn : null
}

output "primary_endpoint_address" {
  description = "The primary endpoint address of the replication group."
  value       = var.elasticache.enabled ? module.elasticache[0].replication_group_primary_endpoint_address : null
}

output "reader_endpoint_address" {
  description = "The reader endpoint address of the replication group (load-balanced across replicas)."
  value       = var.elasticache.enabled ? module.elasticache[0].replication_group_reader_endpoint_address : null
}

output "port" {
  description = "The port the ElastiCache replication group is listening on."
  value       = var.elasticache.enabled ? module.elasticache[0].replication_group_port : null
}

output "connection_scheme" {
  description = "Connection URI scheme: rediss when transit encryption is enabled, otherwise redis."
  value       = var.elasticache.enabled ? (var.elasticache.transit_encryption_enabled ? "rediss" : "redis") : null
}

output "security_group_id" {
  description = "The ID of the ElastiCache security group."
  value       = var.elasticache.enabled ? module.elasticache[0].security_group_id : null
}

output "iam_user_name" {
  description = "User name to authenticate with when using IAM authentication. Clients pass this as the Redis/Valkey username alongside an IAM-signed token. Null when iam_auth is disabled."
  value       = local.iam_auth_enabled ? local.iam_auth_user_name : null
}

output "iam_user_arn" {
  description = "ARN of the IAM-authenticated ElastiCache user. Grant elasticache:Connect on this ARN, together with the replication group ARN, to the role that connects. Null when iam_auth is disabled."
  value       = local.iam_auth_enabled ? module.user_group[0].users[local.iam_auth_user_name].arn : null
}

output "iam_user_group_id" {
  description = "ID of the user group attached to the replication group (created here, or the reused existing one). Null when iam_auth is disabled."
  value       = local.iam_auth_user_group
}

output "vpc_id" {
  description = "The VPC ID the ElastiCache replication group was deployed into (explicit input or discovered from cluster_name)."
  value       = local.vpc_id
}

output "private_subnet_ids" {
  description = "The private subnet IDs used for the ElastiCache subnet group (explicit input or discovered from cluster_name)."
  value       = local.private_subnet_ids
}

output "k8s_service_fqdns" {
  description = "In-cluster DNS names of the ExternalName Services, keyed by namespace. Empty map when elasticache.k8s_service.enabled = false."
  value = {
    for namespace, svc in kubernetes_service.external_name :
    namespace => "${svc.metadata[0].name}.${namespace}.svc.cluster.local"
  }
}
