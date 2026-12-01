variable "partner_name" {
  description = "Partner identifier, used for resource naming."
  type        = string
}

variable "environment" {
  description = "Deployment environment (e.g. testnet, mainnet)."
  type        = string
}

variable "cluster_name" {
  description = <<-EOT
    Optional EKS cluster name. When set, the VPC ID and private subnets
    (subnets with map_public_ip_on_launch = false) are auto-discovered from
    the cluster, so the module can be deployed as a standalone stack without
    wiring VPC outputs. Explicitly provided vpc_id / private_subnet_ids /
    private_subnet_cidr_blocks always take precedence over discovered values.

    EKS discovery only sees subnets in the cluster VPC configuration. When
    nodes or pods use additional subnets (for example, Karpenter discovery
    subnets), pass their CIDRs explicitly through private_subnet_cidr_blocks
    or additional_allowed_cidr_blocks.
  EOT
  type        = string
  default     = null
}

variable "vpc_id" {
  description = "VPC ID to deploy ElastiCache into. Overrides the value discovered from cluster_name when set."
  type        = string
  default     = null
}

variable "private_subnet_ids" {
  description = "List of private subnet IDs for the ElastiCache subnet group. Overrides subnets discovered from cluster_name when non-empty."
  type        = list(string)
  default     = []
}

variable "private_subnet_cidr_blocks" {
  description = "CIDR blocks of private subnets, merged into ElastiCache security group ingress. Overrides CIDRs discovered from cluster_name when non-empty."
  type        = list(string)
  default     = []
}

variable "elasticache" {
  description = <<-EOT
    ElastiCache (Valkey/Redis) replication group configuration.
    Set enabled = false to skip all ElastiCache resources.

    Two deployment profiles:
      Testnet: node_type = cache.r7g.large,   data_tiering_enabled = false (default)
      Mainnet: node_type = cache.r6gd.xlarge,  data_tiering_enabled = true
  EOT

  type = object({
    enabled = optional(bool, false)

    # Naming
    replication_group_id = optional(string, null) # override computed "{partner_name}-{environment}" identifier

    # Engine
    engine         = optional(string, "valkey")
    engine_version = optional(string, "7.2")

    # Instance
    node_type            = optional(string, "cache.r7g.large")
    num_cache_clusters   = optional(number, 3) # 1 primary + 2 replicas
    port                 = optional(number, 6379)
    data_tiering_enabled = optional(bool, false)

    # High availability
    multi_az_enabled           = optional(bool, true)
    automatic_failover_enabled = optional(bool, true)

    # Encryption
    at_rest_encryption_enabled = optional(bool, true)
    transit_encryption_enabled = optional(bool, true)

    # Auth
    # NOTE: auth_token is stored in state as the AWS provider does not yet support write-only
    # auth_token_wo for aws_elasticache_replication_group. Track upstream progress:
    # https://github.com/hashicorp/terraform-provider-aws/pull/44260
    auth_token = optional(string, null) # requires transit_encryption_enabled = true

    # Maintenance & backups
    maintenance_window       = optional(string, "Mon:00:00-Mon:03:00")
    snapshot_retention_limit = optional(number, 7)
    snapshot_window          = optional(string, "03:00-05:00")

    # Parameters
    parameters = optional(list(object({
      name  = string
      value = string
    })), [])

    # Security group
    additional_allowed_cidr_blocks = optional(list(string), [])

    # ── RBAC with IAM authentication ────────────────────────────────────────────
    # Creates an ElastiCache RBAC user whose authentication_mode is "iam", puts it
    # in a user group, and attaches that group to the replication group. Pods
    # authenticate with a short-lived token minted from their IRSA role, so there
    # is no password to keep in state, Secrets Manager or a Kubernetes Secret.
    #
    # Attaching a user group is an in-place ModifyReplicationGroup -- the cluster
    # is never replaced. It does switch the cluster to RBAC though, so every
    # connection is then resolved against a user. default_user below is what an
    # unauthenticated client gets; its defaults reproduce today's open access so
    # existing clients keep working while they migrate.
    iam_auth = optional(object({
      enabled = optional(bool, false)

      # Reuse a user group that already exists instead of creating one. When set,
      # neither the group nor its default user are managed here -- the IAM user is
      # only associated with the given group, which must use the Redis engine.
      existing_user_group_id = optional(string, null)

      # ID of the user group created when existing_user_group_id is null.
      user_group_id = optional(string, null) # defaults to "{replication_group_id}-users"

      # The IAM-authenticated user. ElastiCache requires user_name == user_id in
      # IAM mode, so one name drives both.
      user_name = optional(string, null) # defaults to "{replication_group_id}-iam"

      # ACL for the IAM user. The default grants unrestricted data-plane access,
      # which is what clients hold today in the absence of RBAC; narrow it per
      # workload once the command set in use is known.
      access_string = optional(string, "on ~* &* +@all")

      # Default user of the group created here. RBAC requires every user group to
      # contain a user named "default". It is always no-password-required: a
      # password would land in state -- the same problem that keeps auth_token
      # awkward -- and auth_token cannot coexist with RBAC anyway.
      #   access = "open"     -> "on ~* &* +@all": unauthenticated clients keep
      #                          today's access while they move to IAM auth.
      #   access = "disabled" -> "off -@all": only the IAM user can connect.
      default_user = optional(object({
        user_id = optional(string, null) # defaults to "{replication_group_id}-default"
        access  = optional(string, "open")
      }), {})
    }), {})

    # ── Kubernetes ExternalName Service ─────────────────────────────────────────
    # Publishes the replication group primary endpoint as a stable in-cluster DNS
    # name, so pods connect to <name>.<namespace>.svc.cluster.local instead of the
    # AWS-generated hostname. One Service is created per namespace, each with its
    # own name, annotations and labels.
    #
    # The target namespaces must already exist. They are created by
    # modules/k8s-coprocessor-deps (k8s.namespaces), and Terraform has no
    # dependency edge between that module and this one, so on a greenfield
    # single-pass apply enable this only once those namespaces are in place.
    k8s_service = optional(object({
      enabled = optional(bool, false)

      # Baseline applied to every namespace. A namespace's own values are
      # merged on top, per key, so an annotation can target one namespace
      # without appearing in the others.
      name        = optional(string, "redis")
      annotations = optional(map(string), {})
      labels      = optional(map(string), {})

      # Map key = namespace. One ExternalName Service per enabled entry.
      namespaces = optional(map(object({
        enabled     = optional(bool, true)
        name        = optional(string, null) # null keeps the baseline name
        annotations = optional(map(string), {})
        labels      = optional(map(string), {})
      })), { coproc = {} })
    }), {})
  })

  default = { enabled = false }

  validation {
    condition     = !var.elasticache.data_tiering_enabled || startswith(var.elasticache.node_type, "cache.r6gd.")
    error_message = "data_tiering_enabled = true requires an r6gd node type (e.g. cache.r6gd.xlarge). Only the r6gd family supports data tiering."
  }

  validation {
    condition     = !startswith(var.elasticache.node_type, "cache.r6gd.") || var.elasticache.data_tiering_enabled
    error_message = "r6gd node types require data_tiering_enabled = true."
  }

  validation {
    condition     = !(var.elasticache.multi_az_enabled || var.elasticache.automatic_failover_enabled) || var.elasticache.num_cache_clusters >= 2
    error_message = "multi_az_enabled or automatic_failover_enabled requires at least 2 cache clusters (1 primary + 1 replica)."
  }

  validation {
    condition     = !var.elasticache.multi_az_enabled || var.elasticache.automatic_failover_enabled
    error_message = "multi_az_enabled requires automatic_failover_enabled = true."
  }

  validation {
    condition     = var.elasticache.auth_token == null || var.elasticache.transit_encryption_enabled
    error_message = "auth_token can only be set when transit_encryption_enabled = true."
  }

  validation {
    condition     = !var.elasticache.iam_auth.enabled || var.elasticache.enabled
    error_message = "iam_auth.enabled = true requires elasticache.enabled = true: there is no replication group to attach the user group to."
  }

  validation {
    condition     = !var.elasticache.iam_auth.enabled || var.elasticache.transit_encryption_enabled
    error_message = "iam_auth.enabled = true requires transit_encryption_enabled = true: ElastiCache only accepts a user group on a replication group with in-transit encryption."
  }

  validation {
    condition     = !var.elasticache.iam_auth.enabled || var.elasticache.auth_token == null
    error_message = "iam_auth.enabled = true cannot be combined with auth_token: ElastiCache rejects a user group on an AUTH-token-enabled replication group (\"User group can't be associated with auth token enabled\"). Clear auth_token to migrate from AUTH to RBAC."
  }

  validation {
    condition = !var.elasticache.iam_auth.enabled || (
      var.elasticache.engine == "valkey"
      ? tonumber(var.elasticache.engine_version) >= 7.2
      : tonumber(var.elasticache.engine_version) >= 7
    )
    error_message = "iam_auth.enabled = true requires Valkey >= 7.2 or Redis OSS >= 7.0: IAM authentication is not available on earlier engine versions."
  }

  validation {
    condition     = var.elasticache.iam_auth.existing_user_group_id == null || var.elasticache.iam_auth.user_group_id == null
    error_message = "Set either iam_auth.existing_user_group_id (reuse a group) or iam_auth.user_group_id (name the group to create), not both."
  }

  validation {
    condition     = contains(["open", "disabled"], var.elasticache.iam_auth.default_user.access)
    error_message = "iam_auth.default_user.access must be \"open\" (unauthenticated clients keep full access) or \"disabled\" (only IAM-authenticated clients can connect)."
  }

  validation {
    condition     = !var.elasticache.k8s_service.enabled || var.elasticache.enabled
    error_message = "k8s_service.enabled = true requires elasticache.enabled = true: without a replication group there is no endpoint for the ExternalName Service to point at."
  }

  validation {
    condition     = !var.elasticache.k8s_service.enabled || length([for ns, cfg in var.elasticache.k8s_service.namespaces : ns if cfg.enabled]) > 0
    error_message = "k8s_service.enabled = true requires at least one enabled entry in k8s_service.namespaces."
  }
}
