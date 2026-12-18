# ***************************************
#  RDS IAM database authentication
#
#  Lets coprocessor workloads log in with IAM tokens instead of a password.
#  Nothing switches until coprocessor_user is granted rds_iam in Postgres,
#  which is done outside Terraform.
# ***************************************
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}
data "aws_partition" "current" {}

locals {
  rds_iam_enabled = var.k8s.enabled && var.k8s.rds_iam_auth.enabled

  rds_iam_client_service_accounts = local.rds_iam_enabled ? {
    for sa in var.k8s.rds_iam_auth.client_service_accounts : "${sa.namespace}/${sa.name}" => sa
  } : {}

  # Roles that already exist for other AWS access get the connect policy added.
  # db-admin needs it for one-off jobs that write coprocessor_user's tables,
  # such as the ciphertext_digest restore, once the master no longer can.
  rds_iam_attached_roles = local.rds_iam_enabled ? toset([
    for key in ["tx-sender", "sns-worker", "db-admin"] : key if contains(keys(local.service_accounts), key)
  ]) : toset([])

  rds_iam_role_name = "coprocessor-db-client-${var.partner_name}-${var.environment}"
}

resource "aws_iam_policy" "rds_connect" {
  count = local.rds_iam_enabled ? 1 : 0

  name = "coprocessor-db-connect-${var.partner_name}-${var.environment}"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "AllowRDSIAMConnect"
      Effect   = "Allow"
      Action   = ["rds-db:connect"]
      Resource = "arn:${data.aws_partition.current.partition}:rds-db:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:dbuser:${var.rds_instance_resource_id}/coprocessor_user"
    }]
  })

  lifecycle {
    precondition {
      condition     = var.rds_instance_resource_id != null && var.rds_instance_hostname != null
      error_message = "k8s.rds_iam_auth.enabled = true requires rds_instance_resource_id and rds_instance_hostname (from the rds module)."
    }
  }
}

# One role for clients that need no other AWS access.
data "aws_iam_policy_document" "rds_db_client_assume_role" {
  count = length(local.rds_iam_client_service_accounts) > 0 ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:sub"
      values   = [for sa in local.rds_iam_client_service_accounts : "system:serviceaccount:${sa.namespace}:${sa.name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "rds_db_client" {
  count = length(local.rds_iam_client_service_accounts) > 0 ? 1 : 0

  name               = local.rds_iam_role_name
  assume_role_policy = data.aws_iam_policy_document.rds_db_client_assume_role[0].json
}

resource "aws_iam_role_policy_attachment" "rds_db_client" {
  count = length(local.rds_iam_client_service_accounts) > 0 ? 1 : 0

  role       = aws_iam_role.rds_db_client[0].name
  policy_arn = aws_iam_policy.rds_connect[0].arn
}

resource "aws_iam_role_policy_attachment" "rds_connect" {
  for_each = local.rds_iam_attached_roles

  role       = aws_iam_role.service_account[each.key].name
  policy_arn = aws_iam_policy.rds_connect[0].arn
}

resource "kubernetes_service_account" "rds_db_client" {
  for_each = local.rds_iam_client_service_accounts

  metadata {
    name      = each.value.name
    namespace = each.value.namespace

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "service-account" },
    )

    annotations = {
      "terraform.io/module"        = "k8s"
      "eks.amazonaws.com/role-arn" = aws_iam_role.rds_db_client[0].arn
    }
  }

  depends_on = [kubernetes_namespace.this, aws_iam_role_policy_attachment.rds_db_client]
}
