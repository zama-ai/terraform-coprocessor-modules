# ***************************************
#  Locals
# ***************************************
locals {
  namespace = var.k8s.default_namespace

  # Testnet estimates use seven-day block rates observed 2026-11-05; confirm before rollout.
  # Mainnet values remain mocks.
  branch_activation_block_defaults = {
    testnet = {
      # Estimated around 2026-11-13 12:11 CET (11:11 UTC) on Sepolia.
      ethereum = 12126200
      # Estimated around 2026-11-13 12:01 CET (11:01 UTC) on Polygon Amoy.
      polygon = 52745000
    }
    mainnet = { ethereum = 999999999, polygon = 999999999 }
  }
  branch_activation_blocks = {
    for chain, height in var.k8s.branch_activation_blocks : chain => (
      height != null ? height : try(local.branch_activation_block_defaults[var.environment][chain], null)
    )
  }

  # Strip the ARN prefix to get the bare issuer hostname used as the OIDC condition key
  # e.g., "arn:aws:iam::123456789012:oidc-provider/oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE"
  #     → "oidc.eks.us-east-1.amazonaws.com/id/EXAMPLE"
  oidc_provider_id = replace(var.oidc_provider_arn, "/^.*oidc-provider\\//", "")

  # In-cluster FQDN of each ExternalName Service, keyed by Service *name*.
  # The coprocessor ConfigMap looks endpoints up here rather than by map key,
  # so an entry may be keyed freely once external_name_services[*].name is set.
  # Grouped because the same name may be published in several namespaces; the
  # first by map key wins, which is the only deterministic choice available.
  external_name_fqdns = {
    for name, services in {
      for service in values(kubernetes_service.external_name) :
      service.metadata[0].name => service...
    } : name => "${name}.${services[0].metadata[0].namespace}.svc.cluster.local"
  }

  # ── Built-in service accounts ──────────────────────────────────────────────
  builtin_coprocessor_sa = {
    name      = "coprocessor"
    namespace = local.namespace
    s3_bucket_access = {
      (var.k8s.service_accounts.coprocessor.s3_bucket_key) = { actions = ["s3:*Object", "s3:ListBucket"] }
    }
    rds_master_secret_access = false
    kms_key_access           = false
    elasticache_access       = var.k8s.service_accounts.coprocessor.elasticache_access
    iam_role_name_override   = null
    iam_policy_statements    = []
    labels                   = {}
    annotations              = {}
  }

  builtin_sns_worker_sa = {
    name      = "sns-worker"
    namespace = local.namespace
    s3_bucket_access = {
      (var.k8s.service_accounts.sns_worker.s3_bucket_key) = { actions = ["s3:*Object", "s3:ListBucket"] }
    }
    rds_master_secret_access = false
    kms_key_access           = var.k8s.service_accounts.sns_worker.kms_key_access
    elasticache_access       = false
    iam_role_name_override   = null
    iam_policy_statements    = []
    labels                   = {}
    annotations              = {}
  }

  # Defaults are selected centrally, not repeated in each operator's tfvars.
  db_admin_default_source_bucket_arns = {
    mainnet = toset(["arn:aws:s3:::zama-mainnet-coprocessor-table-dump"])
    testnet = toset(["arn:aws:s3:::zama-testnet-coprocessor-table-dump"])
  }
  db_admin_source_bucket_arns = (
    var.k8s.service_accounts.db_admin.source_bucket_arns != null
    ? var.k8s.service_accounts.db_admin.source_bucket_arns
    : lookup(local.db_admin_default_source_bucket_arns, var.environment, toset([]))
  )

  builtin_db_admin_sa = {
    name                     = "db-admin"
    namespace                = "coproc-admin"
    s3_bucket_access         = {}
    rds_master_secret_access = true
    kms_key_access           = false
    elasticache_access       = false
    iam_role_name_override   = null
    iam_policy_statements = length(local.db_admin_source_bucket_arns) > 0 ? [
      {
        sid        = "AllowSourceBucketList"
        effect     = "Allow"
        actions    = ["s3:ListBucket"]
        resources  = tolist(local.db_admin_source_bucket_arns)
        conditions = []
      },
      {
        sid        = "AllowSourceObjectRead"
        effect     = "Allow"
        actions    = ["s3:GetObject"]
        resources  = [for arn in local.db_admin_source_bucket_arns : "${arn}/*"]
        conditions = []
      }
    ] : []
    labels      = {}
    annotations = {}
  }

  builtin_tx_sender_sa = {
    name                     = "tx-sender"
    namespace                = "gw-blockchain"
    s3_bucket_access         = {}
    rds_master_secret_access = false
    kms_key_access           = var.k8s.service_accounts.tx_sender.kms_key_access
    elasticache_access       = false
    iam_role_name_override   = null
    iam_policy_statements    = []
    labels                   = {}
    annotations              = {}
  }

  builtin_s3_migrate_sa = {
    name      = "s3-migrate"
    namespace = "coproc-admin"
    s3_bucket_access = {
      (var.k8s.service_accounts.s3_migrate.s3_bucket_key) = {
        actions = ["s3:PutObject", "s3:GetObject", "s3:ListBucket", "s3:AbortMultipartUpload"]
      }
    }
    rds_master_secret_access = false
    kms_key_access           = false
    elasticache_access       = false
    iam_role_name_override   = null
    iam_policy_statements = [
      {
        sid        = "AllowSourceBucketRead"
        effect     = "Allow"
        actions    = ["s3:GetObject", "s3:ListBucket"]
        resources  = ["*"]
        conditions = []
      }
    ]
    labels      = {}
    annotations = {}
  }

  # ── Built-in storage classes ───────────────────────────────────────────────
  builtin_gp3 = {
    provisioner            = "ebs.csi.aws.com"
    reclaim_policy         = "Delete"
    volume_binding_mode    = "WaitForFirstConsumer"
    allow_volume_expansion = true
    parameters = {
      type      = "gp3"
      fsType    = "ext4"
      encrypted = "true"
    }
    annotations = { "storageclass.kubernetes.io/is-default-class" = "true" }
    labels      = {}
  }

  # ── Merged maps — extra entries with the same key override the built-in ────
  service_accounts = merge(
    var.k8s.service_accounts.coprocessor.enabled ? { coprocessor = local.builtin_coprocessor_sa } : {},
    var.k8s.service_accounts.sns_worker.enabled ? { sns-worker = local.builtin_sns_worker_sa } : {},
    var.k8s.service_accounts.db_admin.enabled ? { db-admin = local.builtin_db_admin_sa } : {},
    var.k8s.service_accounts.tx_sender.enabled ? { tx-sender = local.builtin_tx_sender_sa } : {},
    var.k8s.service_accounts.s3_migrate.enabled ? { s3-migrate = local.builtin_s3_migrate_sa } : {},
    var.k8s.service_accounts.extra,
  )

  storage_classes = merge(
    var.k8s.storage_classes.gp3.enabled ? { gp3 = local.builtin_gp3 } : {},
    var.k8s.storage_classes.extra,
  )

  # ── RDS master-user secrets granted by rds_master_secret_access ────────────
  # Filtering with `if arn != null` (rather than compact()) keeps the list length
  # known at plan time: the ARNs are unknown-but-non-null module outputs when the
  # instances are enabled, and plainly null when disabled. A plan-time-known length
  # is required because it gates the dynamic "statement" block below.
  rds_master_secret_arns = [
    for arn in [var.rds_master_secret_arn, var.listener_rds_master_secret_arn] : arn
    if arn != null
  ]

  # ── ElastiCache ARNs granted by elasticache_access ─────────────────────────
  # elasticache:Connect is authorised against both the replication group and the
  # RBAC user the connection authenticates as, so both ARNs must be present for
  # the grant to be usable. Same plan-time-known-length reasoning as above.
  elasticache_connect_arns = [
    for arn in [var.elasticache_replication_group_arn, var.elasticache_iam_user_arn] : arn
    if arn != null
  ]

  # ── Common labels applied to every Kubernetes resource ────────────────────
  common_labels = {
    "app.kubernetes.io/name"       = "coprocessor"
    "app.kubernetes.io/part-of"    = "zama-protocol"
    "app.kubernetes.io/managed-by" = "terraform"
  }

  # ConfigMaps use an explicit namespace list, matching the existing deployments.
  coprocessor_config_namespaces = toset([
    "coproc", "eth-blockchain", "gw-blockchain", "polygon-blockchain", "bnb-blockchain",
  ])

  # RDS policies cover the coprocessor namespaces plus administration and monitoring.
  rds_client_namespaces = var.k8s.security_group_policies.rds_client.namespaces != null ? toset(var.k8s.security_group_policies.rds_client.namespaces) : setunion(
    local.coprocessor_config_namespaces,
    toset(["coproc-admin", "monitoring"]),
  )

  # ── SecurityGroupPolicy expansion ─────────────────────────────────────────
  # Built-in rds_client policy: one SecurityGroupPolicy per listed namespace,
  # attaching the rds-client SG to any pod whose template carries the
  # configured opt-in label. The for_each map keys depend only on statically
  # known inputs (the namespaces list) so plan can determine instance keys
  # without waiting for the SG ID to be known. The SG ID null check is
  # enforced via a resource-level precondition below.
  rds_client_policies = (
    var.k8s.enabled
    && var.k8s.security_group_policies.rds_client.enabled
    ) ? {
    for ns in local.rds_client_namespaces :
    "rds-client-${ns}" => {
      name      = "rds-client"
      namespace = ns
      pod_selector = {
        (var.k8s.security_group_policies.rds_client.pod_label_key) = var.k8s.security_group_policies.rds_client.pod_label_value
      }
      security_group_ids = [var.rds_client_security_group_id]
    }
  } : {}

  # Same expansion for the dedicated listener database. A separate SG under a
  # separate label: a pod reaches only the database whose label it carries.
  listener_rds_client_policies = (
    var.k8s.enabled
    && var.k8s.security_group_policies.listener_rds_client.enabled
    ) ? {
    for ns in var.k8s.security_group_policies.listener_rds_client.namespaces :
    "listener-rds-client-${ns}" => {
      name      = "listener-rds-client"
      namespace = ns
      pod_selector = {
        (var.k8s.security_group_policies.listener_rds_client.pod_label_key) = var.k8s.security_group_policies.listener_rds_client.pod_label_value
      }
      security_group_ids = [var.listener_rds_client_security_group_id]
    }
  } : {}

  security_group_policies = merge(
    local.rds_client_policies,
    local.listener_rds_client_policies,
    {
      for key, cfg in var.k8s.security_group_policies.extra :
      key => {
        name               = key
        namespace          = cfg.namespace
        pod_selector       = cfg.pod_selector
        security_group_ids = cfg.security_group_ids
      }
    },
  )
}

# ***************************************
#  Storage Classes
# ***************************************
resource "kubernetes_storage_class_v1" "this" {
  for_each = var.k8s.enabled ? local.storage_classes : {}

  metadata {
    name        = each.key
    annotations = each.value.annotations
    labels      = each.value.labels
  }

  storage_provisioner    = each.value.provisioner
  reclaim_policy         = each.value.reclaim_policy
  volume_binding_mode    = each.value.volume_binding_mode
  allow_volume_expansion = each.value.allow_volume_expansion
  parameters             = each.value.parameters
}

# ***************************************
#  Kubernetes Namespaces
# ***************************************
resource "kubernetes_namespace" "this" {
  for_each = var.k8s.enabled ? { for key, config in var.k8s.namespaces : key => config if config.enabled } : {}

  metadata {
    name = each.key

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "namespace" },
      each.value.labels,
    )

    annotations = merge({
      "terraform.io/module" = "k8s"
    }, each.value.annotations)
  }
}

# ***************************************
#  IAM: role and policy(s) for Kubernetes Service Accounts
# ***************************************
data "aws_iam_policy_document" "service_account" {
  for_each = var.k8s.enabled ? local.service_accounts : {}

  dynamic "statement" {
    for_each = each.value.iam_policy_statements

    content {
      sid       = statement.value.sid
      effect    = statement.value.effect
      actions   = statement.value.actions
      resources = statement.value.resources

      dynamic "condition" {
        for_each = statement.value.conditions

        content {
          test     = condition.value.test
          variable = condition.value.variable
          values   = condition.value.values
        }
      }
    }
  }

  # Auto-generated S3 statements from s3_bucket_access.
  # One statement per bucket entry; actions and ARN resolved from var.s3_bucket_arns.
  dynamic "statement" {
    for_each = {
      for bucket_key, bucket_cfg in each.value.s3_bucket_access : bucket_key => {
        arn     = var.s3_bucket_arns[bucket_key]
        actions = bucket_cfg.actions
      }
      if contains(keys(var.s3_bucket_arns), bucket_key)
    }
    iterator = bucket

    content {
      sid       = "AllowS3${replace(title(bucket.key), "-", "")}"
      effect    = "Allow"
      actions   = bucket.value.actions
      resources = [bucket.value.arn, "${bucket.value.arn}/*"]
    }
  }

  # Auto-generated Secrets Manager statement from rds_master_secret_access.
  # Grants GetSecretValue + DescribeSecret on every RDS master user secret
  # supplied (coprocessor and, when enabled, listener).
  dynamic "statement" {
    for_each = each.value.rds_master_secret_access && length(local.rds_master_secret_arns) > 0 ? [1] : []

    content {
      sid       = "AllowRDSMasterSecretAccess"
      effect    = "Allow"
      actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      resources = local.rds_master_secret_arns
    }
  }

  # Auto-generated KMS statement from kms_key_access.
  # Grants Sign/Verify/DescribeKey/GetPublicKey on the coprocessor KMS keypair.
  dynamic "statement" {
    for_each = each.value.kms_key_access && var.kms_key_arn != null ? [1] : []

    content {
      sid       = "AllowKMSKeyAccess"
      effect    = "Allow"
      actions   = ["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign", "kms:Verify"]
      resources = [var.kms_key_arn]
    }
  }

  # Auto-generated ElastiCache statement from elasticache_access.
  # Lets the pod mint a short-lived IAM auth token for the RBAC user instead of
  # holding a Redis password. Requires both the replication group ARN and the
  # user ARN, hence the length check.
  dynamic "statement" {
    for_each = each.value.elasticache_access && length(local.elasticache_connect_arns) == 2 ? [1] : []

    content {
      sid       = "AllowElastiCacheConnect"
      effect    = "Allow"
      actions   = ["elasticache:Connect"]
      resources = local.elasticache_connect_arns
    }
  }
}

data "aws_iam_policy_document" "service_account_assume_role" {
  for_each = var.k8s.enabled ? local.service_accounts : {}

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
      values   = ["system:serviceaccount:${coalesce(each.value.namespace, local.namespace)}:${each.value.name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "service_account" {
  for_each = var.k8s.enabled ? local.service_accounts : {}

  name   = coalesce(each.value.iam_role_name_override, "${each.key}-${var.partner_name}-${var.environment}")
  policy = data.aws_iam_policy_document.service_account[each.key].json

  lifecycle {
    precondition {
      condition     = !each.value.elasticache_access || length(local.elasticache_connect_arns) == 2
      error_message = "elasticache_access = true requires both var.elasticache_replication_group_arn and var.elasticache_iam_user_arn (typically wired from module.elasticache with elasticache.iam_auth.enabled = true). Without them the grant would be silently empty."
    }
  }
}

resource "aws_iam_role" "service_account" {
  for_each = var.k8s.enabled ? local.service_accounts : {}

  name               = coalesce(each.value.iam_role_name_override, "${each.key}-${var.partner_name}-${var.environment}")
  assume_role_policy = data.aws_iam_policy_document.service_account_assume_role[each.key].json
}

resource "aws_iam_role_policy_attachment" "service_account" {
  for_each = var.k8s.enabled ? local.service_accounts : {}

  role       = aws_iam_role.service_account[each.key].name
  policy_arn = aws_iam_policy.service_account[each.key].arn
}

# ***************************************
#  Kubernetes ConfigMaps
# ***************************************
resource "kubernetes_config_map" "db_admin_config" {
  count = var.k8s.enabled && var.k8s.config_maps.db_admin.enabled ? 1 : 0

  metadata {
    name      = "db-admin-config"
    namespace = "coproc-admin"

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "db-admin-config" },
    )
  }

  data = {
    RDS_ADMIN_SECRET_ID          = var.rds_master_secret_arn
    LISTENER_RDS_ADMIN_SECRET_ID = var.listener_rds_master_secret_arn
    AWS_KMS_KEY_ID               = var.kms_key_arn
    S3_BUCKET_NAME               = lookup(var.s3_bucket_names, var.k8s.service_accounts.s3_migrate.s3_bucket_key, null)
  }

  depends_on = [kubernetes_namespace.this]
}

resource "kubernetes_config_map" "coprocessor_config" {
  for_each = (
    var.k8s.enabled && var.k8s.config_maps.coprocessor.enabled
    ? toset(var.k8s.config_maps.coprocessor.namespaces)
    : toset([])
  )

  metadata {
    name      = "coprocessor-config"
    namespace = each.key

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "coprocessor-config" },
    )
  }

  data = merge({
    DATABASE_ENDPOINT          = lookup(local.external_name_fqdns, "coprocessor-database", null)
    LISTENER_DATABASE_ENDPOINT = lookup(local.external_name_fqdns, "listener-database", null)
    S3_BUCKET_NAME             = lookup(var.s3_bucket_names, var.k8s.service_accounts.sns_worker.s3_bucket_key, null)
    }, local.branch_activation_blocks.ethereum != null ? {
    ETH_FHEVM_BRANCH_ACTIVATION_BLOCK = tostring(local.branch_activation_blocks.ethereum)
    } : {}, local.branch_activation_blocks.polygon != null ? {
    POLYGON_FHEVM_BRANCH_ACTIVATION_BLOCK = tostring(local.branch_activation_blocks.polygon)
  } : {})

  depends_on = [kubernetes_namespace.this]
}

resource "kubernetes_config_map" "coprocessor_tx_sender" {
  count = var.k8s.enabled && var.k8s.service_accounts.tx_sender.enabled && var.k8s.service_accounts.tx_sender.kms_key_access ? 1 : 0

  metadata {
    name      = "coprocessor-tx-sender"
    namespace = "gw-blockchain"

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "coprocessor-tx-sender" },
    )
  }

  data = {
    AWS_KEY_ID = var.kms_key_arn
  }

  depends_on = [kubernetes_namespace.this]
}

resource "kubernetes_config_map" "coprocessor_sns_worker" {
  count = var.k8s.enabled && var.k8s.service_accounts.sns_worker.enabled && var.k8s.service_accounts.sns_worker.kms_key_access ? 1 : 0

  metadata {
    name      = "coprocessor-sns-worker"
    namespace = local.namespace

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "coprocessor-sns-worker" },
    )
  }

  data = {
    AWS_KEY_ID = var.kms_key_arn
  }

  depends_on = [kubernetes_namespace.this]
}

# ***************************************
#  Kubernetes Service Accounts
# ***************************************
resource "kubernetes_service_account" "this" {
  for_each = var.k8s.enabled ? local.service_accounts : {}

  metadata {
    name      = each.value.name
    namespace = coalesce(each.value.namespace, local.namespace)

    labels = merge(
      local.common_labels,
      { "app.kubernetes.io/component" = "service-account" },
      each.value.labels,
    )

    annotations = merge(
      { "terraform.io/module" = "k8s" },
      { "eks.amazonaws.com/role-arn" = aws_iam_role.service_account[each.key].arn },
      each.value.annotations,
    )
  }

  depends_on = [kubernetes_namespace.this, aws_iam_role_policy_attachment.service_account]
}

# ***************************************
#  ExternalName Services (RDS, ElastiCache, etc.)
# ***************************************
resource "kubernetes_service" "external_name" {
  for_each = var.k8s.enabled ? { for key, config in var.k8s.external_name_services : key => config if config.enabled } : {}

  metadata {
    name        = coalesce(each.value.name, each.key)
    namespace   = coalesce(each.value.namespace, local.namespace)
    annotations = each.value.annotations
  }

  spec {
    type          = "ExternalName"
    external_name = split(":", each.value.endpoint)[0]
  }

  depends_on = [kubernetes_namespace.this]
}

# ***************************************
#  SecurityGroupPolicy (EKS Security Groups for Pods)
#
#  Selects pods by label (or SA label) and attaches AWS security groups to the
#  pod's branch ENI. The CRD vpcresources.k8s.aws/v1beta1.SecurityGroupPolicy
#  is installed automatically by EKS via the VPC Resource Controller; pods
#  must schedule on trunk-ENI-capable instance types to receive the SG.
# ***************************************
resource "kubernetes_manifest" "security_group_policy" {
  for_each = local.security_group_policies

  manifest = {
    apiVersion = "vpcresources.k8s.aws/v1beta1"
    kind       = "SecurityGroupPolicy"
    metadata = {
      name      = each.value.name
      namespace = each.value.namespace
      labels = merge(
        local.common_labels,
        { "app.kubernetes.io/component" = "security-group-policy" },
      )
    }
    spec = {
      podSelector = {
        matchLabels = each.value.pod_selector
      }
      securityGroups = {
        groupIds = each.value.security_group_ids
      }
    }
  }

  lifecycle {
    precondition {
      condition     = alltrue([for sg in each.value.security_group_ids : sg != null])
      error_message = "All security_group_ids in a SecurityGroupPolicy must be non-null. For the built-in rds_client policy, this means var.rds_client_security_group_id must be supplied (typically wired from module.rds.rds_client_security_group_id) when k8s.security_group_policies.rds_client.enabled = true. Likewise var.listener_rds_client_security_group_id (from module.listener_rds.rds_client_security_group_id) when k8s.security_group_policies.listener_rds_client.enabled = true."
    }
  }

  depends_on = [kubernetes_namespace.this]
}
