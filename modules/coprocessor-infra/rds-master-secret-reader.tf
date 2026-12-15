# ***************************************
# Read access to the RDS-managed master secret, for one-off admin Jobs
# ***************************************
#
# Lets a Job fetch the master credentials at runtime (for example to grant
# rds_iam), so they are never stored in the cluster.

locals {
  rds_master_secret_reader_enabled = var.enable_rds && var.rds_master_secret_reader_service_account != null
}

resource "aws_iam_policy" "rds_master_secret_reader" {
  count = local.rds_master_secret_reader_enabled ? 1 : 0

  name        = var.rds_master_secret_reader_role_name
  description = "Read the RDS-managed master secret of ${local.db_identifier}"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "FindMasterSecret"
        Effect   = "Allow"
        Action   = ["rds:DescribeDBInstances"]
        Resource = module.rds_instance[0].db_instance_arn
      },
      {
        Sid      = "ReadMasterSecret"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = module.rds_instance[0].db_instance_master_user_secret_arn
      },
    ]
  })
  tags = var.tags
}

module "iam_assumable_role_rds_master_secret_reader" {
  count = local.rds_master_secret_reader_enabled ? 1 : 0

  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role-with-oidc"
  version = "5.48.0"

  provider_url                  = data.aws_eks_cluster.cluster.identity[0].oidc[0].issuer
  create_role                   = true
  role_name                     = var.rds_master_secret_reader_role_name
  oidc_fully_qualified_subjects = ["system:serviceaccount:${var.rds_master_secret_reader_service_account.namespace}:${var.rds_master_secret_reader_service_account.name}"]
  role_policy_arns              = [aws_iam_policy.rds_master_secret_reader[0].arn]
}

resource "kubernetes_service_account_v1" "rds_master_secret_reader" {
  count = local.rds_master_secret_reader_enabled ? 1 : 0

  metadata {
    name      = var.rds_master_secret_reader_service_account.name
    namespace = var.rds_master_secret_reader_service_account.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = module.iam_assumable_role_rds_master_secret_reader[0].iam_role_arn
    }
  }
}
