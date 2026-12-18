# ***************************************
#  Listener RDS IAM database authentication
#
#  Same as rds-iam.tf, for the dedicated listener database: lets the listeners
#  log in with IAM tokens instead of a password. Nothing switches until the
#  database user is granted rds_iam in Postgres, which is done outside
#  Terraform.
# ***************************************
locals {
  listener_rds_iam_enabled = var.k8s.enabled && var.k8s.listener_rds_iam_auth.enabled

  listener_rds_iam_client_service_accounts = local.listener_rds_iam_enabled ? {
    for sa in var.k8s.listener_rds_iam_auth.client_service_accounts : "${sa.namespace}/${sa.name}" => sa
  } : {}

  # db-admin can already read the listener master secret; this lets its one-off
  # jobs also log in as the listener user once the master no longer can.
  listener_rds_iam_attached_roles = local.listener_rds_iam_enabled ? toset([
    for key in ["db-admin"] : key if contains(keys(local.service_accounts), key)
  ]) : toset([])

  listener_rds_iam_role_name = "listener-db-client-${var.partner_name}-${var.environment}"
}

resource "aws_iam_policy" "listener_rds_connect" {
  count = local.listener_rds_iam_enabled ? 1 : 0

  name = "listener-db-connect-${var.partner_name}-${var.environment}"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "AllowRDSIAMConnect"
      Effect   = "Allow"
      Action   = ["rds-db:connect"]
      Resource = "arn:${data.aws_partition.current.partition}:rds-db:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:dbuser:${var.listener_rds_instance_resource_id}/${var.k8s.listener_rds_iam_auth.db_username}"
    }]
  })

  lifecycle {
    precondition {
      condition     = var.listener_rds_instance_resource_id != null
      error_message = "k8s.listener_rds_iam_auth.enabled = true requires listener_rds_instance_resource_id (from the listener rds module)."
    }
  }
}

# One role for clients that need no other AWS access.
data "aws_iam_policy_document" "listener_rds_db_client_assume_role" {
  count = length(local.listener_rds_iam_client_service_accounts) > 0 ? 1 : 0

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
      values   = [for sa in local.listener_rds_iam_client_service_accounts : "system:serviceaccount:${sa.namespace}:${sa.name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "listener_rds_db_client" {
  count = length(local.listener_rds_iam_client_service_accounts) > 0 ? 1 : 0

  name               = local.listener_rds_iam_role_name
  assume_role_policy = data.aws_iam_policy_document.listener_rds_db_client_assume_role[0].json
}

resource "aws_iam_role_policy_attachment" "listener_rds_db_client" {
  count = length(local.listener_rds_iam_client_service_accounts) > 0 ? 1 : 0

  role       = aws_iam_role.listener_rds_db_client[0].name
  policy_arn = aws_iam_policy.listener_rds_connect[0].arn
}

resource "aws_iam_role_policy_attachment" "listener_rds_connect" {
  for_each = local.listener_rds_iam_attached_roles

  role       = aws_iam_role.service_account[each.key].name
  policy_arn = aws_iam_policy.listener_rds_connect[0].arn
}

resource "kubernetes_service_account" "listener_rds_db_client" {
  for_each = local.listener_rds_iam_client_service_accounts

  metadata {
    name      = each.value.name
    namespace = each.value.namespace

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "service-account" },
    )

    annotations = {
      "terraform.io/module"        = "k8s"
      "eks.amazonaws.com/role-arn" = aws_iam_role.listener_rds_db_client[0].arn
    }
  }

  depends_on = [kubernetes_namespace.this, aws_iam_role_policy_attachment.listener_rds_db_client]
}
