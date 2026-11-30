# ***************************************
#  Data sources (optional EKS discovery)
#
#  When var.cluster_name is set, discover the VPC and its private subnets
#  (map_public_ip_on_launch = false) from the EKS cluster, so the module can
#  run as a standalone stack. Explicit vpc_id / private_subnet_* inputs always
#  win over discovered values.
# ***************************************
data "aws_eks_cluster" "cluster" {
  count = var.cluster_name != null ? 1 : 0
  name  = var.cluster_name
}

data "aws_subnet" "cluster_subnets" {
  for_each = var.cluster_name != null ? toset(data.aws_eks_cluster.cluster[0].vpc_config[0].subnet_ids) : toset([])
  id       = each.value
}

# ***************************************
#  Local variables
# ***************************************
locals {
  # Discovered networking (empty when cluster_name is not set)
  discovered_vpc_id = var.cluster_name != null ? data.aws_eks_cluster.cluster[0].vpc_config[0].vpc_id : null
  discovered_private_subnet_ids = [
    for subnet_id, subnet in data.aws_subnet.cluster_subnets : subnet_id
    if subnet.map_public_ip_on_launch == false
  ]
  discovered_private_subnet_cidr_blocks = [
    for subnet_id, subnet in data.aws_subnet.cluster_subnets : subnet.cidr_block
    if subnet.map_public_ip_on_launch == false
  ]

  # Effective networking: explicit inputs take precedence over discovery.
  # try() keeps locals evaluable when neither is provided (e.g. enabled = false).
  vpc_id                     = try(coalesce(var.vpc_id, local.discovered_vpc_id), null)
  private_subnet_ids         = length(var.private_subnet_ids) > 0 ? var.private_subnet_ids : local.discovered_private_subnet_ids
  private_subnet_cidr_blocks = length(var.private_subnet_cidr_blocks) > 0 ? var.private_subnet_cidr_blocks : local.discovered_private_subnet_cidr_blocks

  replication_group_id = coalesce(
    var.elasticache.replication_group_id,
    substr(
      lower(replace(
        "${var.partner_name}-${var.environment}-redis",
        "/[^a-z0-9-]/", "-"
      )),
      0, 40 # ElastiCache replication group ID max length
    )
  )

  # Parameter group family: valkey7, valkey8, redis7, etc.
  engine_major_version   = floor(tonumber(var.elasticache.engine_version))
  parameter_group_family = "${var.elasticache.engine}${local.engine_major_version}"

  # RBAC / IAM authentication. Names are capped at 40 characters by ElastiCache.
  # The replication group ID is shortened *before* the suffix is appended, so a
  # long ID can never cut the suffixes off and make the three names collide.
  iam_auth_enabled         = var.elasticache.enabled && var.elasticache.iam_auth.enabled
  iam_auth_user_group_id   = coalesce(var.elasticache.iam_auth.user_group_id, "${replace(substr(local.replication_group_id, 0, 34), "/-+$/", "")}-users")
  iam_auth_user_name       = coalesce(var.elasticache.iam_auth.user_name, "${replace(substr(local.replication_group_id, 0, 36), "/-+$/", "")}-iam")
  iam_auth_default_user_id = coalesce(var.elasticache.iam_auth.default_user.user_id, "${replace(substr(local.replication_group_id, 0, 32), "/-+$/", "")}-default")
  iam_auth_default_access  = var.elasticache.iam_auth.default_user.access == "disabled" ? "off -@all" : "on ~* &* +@all"

  # Group attached to the replication group: the reused one when given, otherwise
  # the one created below.
  iam_auth_user_group = local.iam_auth_enabled ? coalesce(
    var.elasticache.iam_auth.existing_user_group_id,
    one(module.user_group[*].group_id),
  ) : null

  # Build one ingress rule per CIDR (upstream module uses aws_vpc_security_group_ingress_rule which requires cidr_ipv4)
  all_allowed_cidrs = concat(local.private_subnet_cidr_blocks, var.elasticache.additional_allowed_cidr_blocks)
  security_group_rules = {
    for idx, cidr in local.all_allowed_cidrs : "ingress_cidr_${idx}" => {
      cidr_ipv4   = cidr
      description = "Allow access on port ${var.elasticache.port} from ${cidr}"
    }
  }
}

# ***************************************
#  ElastiCache Replication Group
# ***************************************
module "elasticache" {
  count = var.elasticache.enabled ? 1 : 0

  source  = "terraform-aws-modules/elasticache/aws"
  version = "~> 1.0"

  replication_group_id = local.replication_group_id
  description          = "ElastiCache ${var.elasticache.engine} for ${var.partner_name}-${var.environment}"

  # Engine
  engine         = var.elasticache.engine
  engine_version = var.elasticache.engine_version

  # Instance
  node_type          = var.elasticache.node_type
  num_cache_clusters = var.elasticache.num_cache_clusters
  port               = var.elasticache.port

  # Data tiering
  data_tiering_enabled = var.elasticache.data_tiering_enabled

  # High availability
  multi_az_enabled           = var.elasticache.multi_az_enabled
  automatic_failover_enabled = var.elasticache.automatic_failover_enabled

  # Encryption
  at_rest_encryption_enabled = var.elasticache.at_rest_encryption_enabled
  transit_encryption_enabled = var.elasticache.transit_encryption_enabled

  # Auth (stored in state until AWS provider supports auth_token_wo)
  auth_token = var.elasticache.auth_token

  # RBAC. Adding or removing a user group is an in-place modify, never a replacement.
  user_group_ids = local.iam_auth_enabled ? [terraform_data.iam_auth_user_group[0].output] : null

  # Maintenance & backups
  maintenance_window       = var.elasticache.maintenance_window
  snapshot_retention_limit = var.elasticache.snapshot_retention_limit
  snapshot_window          = var.elasticache.snapshot_window

  # Parameter group
  create_parameter_group = true
  parameter_group_family = local.parameter_group_family
  parameter_group_name   = "${local.replication_group_id}-params"
  parameters             = var.elasticache.parameters

  # Subnet group
  create_subnet_group = true
  subnet_group_name   = "${local.replication_group_id}-subnets"
  subnet_ids          = local.private_subnet_ids

  # Security group (created by upstream module)
  create_security_group = true
  security_group_name   = "${local.replication_group_id}-sg"
  vpc_id                = local.vpc_id

  security_group_rules = local.security_group_rules

  # Disable CloudWatch log delivery to avoid mock provider issues in tests
  log_delivery_configuration = {}
}

# ***************************************
#  RBAC user group with an IAM-authenticated user
#
#  The user carries authentication_mode.type = "iam", so a client authenticates
#  by presenting its user name plus a token signed with the caller's AWS
#  credentials -- for pods, the IRSA role on their service account. No password
#  is generated, stored in state, or published as a Kubernetes Secret.
#
#  ElastiCache requires user_name == user_id in IAM mode, hence the single name.
#
#  When existing_user_group_id is set the group and its default user belong to
#  someone else: only the user and its association are created here. Otherwise a
#  group is created, which forces a "default" user to exist alongside -- that
#  user is what unauthenticated clients resolve to. default_user.access = "open"
#  keeps today's unrestricted access while clients migrate; "disabled" locks it.
#
#  Users and group always use the Redis engine: a Redis-engine user group can be
#  attached to Redis OSS and Valkey replication groups alike, and it keeps the
#  same no-password "default" user on both.
# ***************************************
module "user_group" {
  count = local.iam_auth_enabled ? 1 : 0

  source  = "terraform-aws-modules/elasticache/aws//modules/user-group"
  version = "~> 1.0"

  create_group        = var.elasticache.iam_auth.existing_user_group_id == null
  create_default_user = var.elasticache.iam_auth.existing_user_group_id == null

  engine        = "redis"
  user_group_id = local.iam_auth_user_group_id

  default_user = {
    user_id             = local.iam_auth_default_user_id
    engine              = "redis"
    access_string       = local.iam_auth_default_access
    authentication_mode = { type = "no-password-required" }
  }

  users = {
    (local.iam_auth_user_name) = {
      user_id             = local.iam_auth_user_name
      user_name           = local.iam_auth_user_name
      engine              = "redis"
      access_string       = var.elasticache.iam_auth.access_string
      authentication_mode = { type = "iam" }

      # Only read when create_group = false; otherwise the association targets
      # the group created above.
      user_group_id = var.elasticache.iam_auth.existing_user_group_id
    }
  }
}

# The submodule's group_id output does not wait for the IAM user to join the
# group, and a reused group ID is a literal with no dependency at all. Routing
# the ID through this resource holds the ModifyReplicationGroup call until every
# user, the group and the association exist -- and, on disable, keeps the group
# alive until the replication group has dropped it.
resource "terraform_data" "iam_auth_user_group" {
  count = local.iam_auth_enabled ? 1 : 0

  input = local.iam_auth_user_group

  depends_on = [module.user_group]
}
