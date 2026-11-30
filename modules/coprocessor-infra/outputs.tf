output "coprocessor_bucket_storage_summary" {
  description = "Summary of the coprocessor bucket storage"
  value = {
    coprocessor_bucket_name        = aws_s3_bucket.coprocessor_bucket.id
    coprocessor_bucket_arn         = aws_s3_bucket.coprocessor_bucket.arn
    coprocessor_bucket_domain_name = aws_s3_bucket.coprocessor_bucket.bucket_domain_name
    coprocessor_bucket_url         = "https://${aws_s3_bucket.coprocessor_bucket.bucket_domain_name}"
  }
}

# Kubernetes Service Account Information
output "k8s_coprocessor_service_account_summary" {
  description = "Summary of the Kubernetes service account for Coprocessor party"
  value = {
    service_account_name              = var.k8s_coprocessor_service_account_name
    service_account_created           = var.create_service_account
    service_account_namespace         = var.k8s_coprocessor_namespace
    service_account_namespace_created = var.create_coprocessor_namespace
    service_account_role_arn          = var.create_service_account ? module.iam_assumable_role_coprocessor.iam_role_arn : null
  }
}

# tx-sender IRSA Information
output "tx_sender_irsa_summary" {
  description = "Summary of the tx-sender IRSA role and ServiceAccount"
  value = var.enable_tx_sender_irsa ? {
    role_name                 = module.iam_assumable_role_tx_sender[0].iam_role_name
    role_arn                  = module.iam_assumable_role_tx_sender[0].iam_role_arn
    service_account_name      = var.tx_sender_service_account_name
    service_account_namespace = var.tx_sender_namespace
    service_account_created   = var.tx_sender_create_service_account
  } : null
}

# sns-worker IRSA Information
output "sns_worker_irsa_summary" {
  description = "Summary of the sns-worker IRSA role and ServiceAccount"
  value = var.enable_sns_worker_irsa ? {
    role_name                 = module.iam_assumable_role_sns_worker[0].iam_role_name
    role_arn                  = module.iam_assumable_role_sns_worker[0].iam_role_arn
    service_account_name      = var.sns_worker_service_account_name
    service_account_namespace = var.sns_worker_namespace
    service_account_created   = var.sns_worker_create_service_account
  } : null
}

# RDS Information
output "rds_summary" {
  description = "Aggregated RDS database information"
  value = var.enable_rds ? {
    db_name  = module.rds_instance[0].db_instance_name
    endpoint = module.rds_instance[0].db_instance_endpoint
    port     = module.rds_instance[0].db_instance_port
    username = nonsensitive(module.rds_instance[0].db_instance_username)
  } : null
}
