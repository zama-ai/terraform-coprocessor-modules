# ***************************************
# RDS IAM database authentication for coprocessor clients
# ***************************************
#
# Lets workloads log in to the coprocessor database with IAM tokens instead of
# a password. Enabling IAM authentication on the instance changes nothing by
# itself: a database user only switches to IAM once it is granted the rds_iam
# role in Postgres, which is done outside Terraform.

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  rds_iam_enabled = var.enable_rds && length(var.rds_iam_db_usernames) > 0
  rds_iam_client_service_accounts = {
    for sa in var.rds_iam_client_service_accounts : "${sa.namespace}/${sa.name}" => sa
  }
}

resource "aws_iam_policy" "rds_connect" {
  count = local.rds_iam_enabled ? 1 : 0

  name        = "${var.rds_iam_client_role_name}-connect"
  description = "rds-db:connect to ${local.db_identifier} as ${join(", ", var.rds_iam_db_usernames)}"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowRdsIamConnect"
        Effect = "Allow"
        Action = ["rds-db:connect"]
        Resource = [
          for user in var.rds_iam_db_usernames :
          "arn:${data.aws_partition.current.partition}:rds-db:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:dbuser:${module.rds_instance[0].db_instance_resource_id}/${user}"
        ]
      },
    ]
  })
  tags = var.tags
}

# One role for clients that need no other AWS access.
module "iam_assumable_role_rds_client" {
  count = local.rds_iam_enabled && length(var.rds_iam_client_service_accounts) > 0 ? 1 : 0

  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role-with-oidc"
  version = "5.48.0"

  provider_url                  = data.aws_eks_cluster.cluster.identity[0].oidc[0].issuer
  create_role                   = true
  role_name                     = var.rds_iam_client_role_name
  oidc_fully_qualified_subjects = [for sa in var.rds_iam_client_service_accounts : "system:serviceaccount:${sa.namespace}:${sa.name}"]
  role_policy_arns              = [aws_iam_policy.rds_connect[0].arn]
}

resource "kubernetes_service_account_v1" "rds_client" {
  for_each = local.rds_iam_enabled && var.rds_iam_client_create_service_accounts ? local.rds_iam_client_service_accounts : {}

  metadata {
    name      = each.value.name
    namespace = each.value.namespace
    annotations = {
      "eks.amazonaws.com/role-arn" = module.iam_assumable_role_rds_client[0].iam_role_arn
    }
  }
}

# Clients that already have an IRSA role from this module keep it and get the
# connect policy added.
resource "aws_iam_role_policy_attachment" "tx_sender_rds_connect" {
  count = local.rds_iam_enabled && var.rds_iam_attach_to_tx_sender && var.enable_tx_sender_irsa ? 1 : 0

  role       = module.iam_assumable_role_tx_sender[0].iam_role_name
  policy_arn = aws_iam_policy.rds_connect[0].arn
}

resource "aws_iam_role_policy_attachment" "sns_worker_rds_connect" {
  count = local.rds_iam_enabled && var.rds_iam_attach_to_sns_worker && var.enable_sns_worker_irsa ? 1 : 0

  role       = module.iam_assumable_role_sns_worker[0].iam_role_name
  policy_arn = aws_iam_policy.rds_connect[0].arn
}
