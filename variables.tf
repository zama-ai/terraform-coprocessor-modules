# ******************************************************
#  Core
# ******************************************************
variable "partner_name" {
  description = "Partner identifier — used as a name prefix across all resources."
  type        = string
}

variable "environment" {
  description = "Deployment environment (e.g. testnet, mainnet)."
  type        = string
}

variable "default_tags" {
  description = "Tags to apply to all resources."
  type        = map(string)
  default     = {}
}

variable "aws_region" {
  description = "AWS region where resources will be deployed."
  type        = string
}

# ******************************************************
#  Kubernetes Provider
# ******************************************************
variable "kubernetes_provider" {
  description = "Kubernetes provider configuration. When eks.enabled = true these are resolved automatically from the EKS module. Set explicitly when bringing your own cluster."
  type = object({
    host                   = optional(string, null)
    cluster_ca_certificate = optional(string, null)
    cluster_name           = optional(string, null)
    oidc_provider_arn      = optional(string, null)
  })
  default = {}
}

# ******************************************************
#  Networking
# ******************************************************
variable "networking" {
  description = "VPC and subnet configuration. Set enabled = false to skip all networking resources."
  type = object({
    enabled = optional(bool, false)

    vpc = optional(object({
      # Base
      cidr               = string
      availability_zones = optional(list(string), []) # leave empty to auto-discover AZs
      single_nat_gateway = optional(bool, false)      # true = one NAT GW shared across AZs (cheaper, less resilient)

      # Subnet CIDR calculation
      private_subnet_cidr_mask = optional(number, 20)
      public_subnet_cidr_mask  = optional(number, 20)

      # Flow logs
      flow_log_enabled         = optional(bool, false)
      flow_log_destination_arn = optional(string, null)
    }), null)

    additional_subnets = optional(object({
      enabled   = optional(bool, false)
      cidr_mask = optional(number, 20)

      # AZs to place additional subnets in. Defaults to vpc.availability_zones.
      # Set to a subset (e.g. ["eu-west-1c"]) to add VPC presence in new AZs
      # without touching the EKS cluster's vpc_config (AWS does not allow
      # changing the AZ set of an existing cluster).
      availability_zones_for_additional_subnets = optional(list(string), null)

      # EKS integration
      expose_for_eks = optional(bool, false)  # add karpenter.sh/discovery tag
      elb_role       = optional(string, null) # "internal" | "public" | null
      tags           = optional(map(string), {})
      node_groups    = optional(list(string), [])
    }), { enabled = false })

    # For usage of an existing VPC (bypasses networking module for RDS)
    existing_vpc = optional(object({
      vpc_id                     = string
      private_subnet_ids         = list(string)
      private_subnet_cidr_blocks = optional(list(string), [])
    }))
  })

  validation {
    condition     = !var.networking.enabled || var.networking.vpc != null
    error_message = "networking.vpc is required when networking.enabled = true."
  }

  validation {
    condition     = var.networking.vpc == null || can(cidrhost(var.networking.vpc.cidr, 0))
    error_message = "networking.vpc.cidr must be a valid IPv4 CIDR block."
  }

  validation {
    condition = var.networking.enabled || (
      var.networking.existing_vpc != null &&
      length(var.networking.existing_vpc.private_subnet_ids) > 0
    )
    error_message = "networking.existing_vpc with non-empty private_subnet_ids is required when networking.enabled = false."
  }
}

# ******************************************************
#  EKS
# ******************************************************
variable "eks" {
  description = "EKS cluster configuration. Set enabled = false to skip all EKS resources."

  type = object({
    enabled = optional(bool, false)

    cluster = optional(object({
      # Naming
      version       = optional(string, "1.35")
      name_override = optional(string, null) # overrides computed "<name>-<env>" cluster name

      # Endpoint access
      endpoint_public_access       = optional(bool, false)
      endpoint_private_access      = optional(bool, true)
      endpoint_public_access_cidrs = optional(list(string), [])

      # Auth
      enable_irsa                      = optional(bool, true)
      enable_creator_admin_permissions = optional(bool, true) # grants the Terraform caller admin access
      admin_role_arns                  = optional(list(string), [])
    }), {})

    addons = optional(object({
      # Standard managed addons; each value is passed verbatim to the upstream eks module
      defaults = optional(map(any), {
        aws-ebs-csi-driver     = { most_recent = true }
        coredns                = { most_recent = true }
        vpc-cni                = { most_recent = true, before_compute = true }
        kube-proxy             = { most_recent = true }
        eks-pod-identity-agent = { most_recent = true, before_compute = true }
      })

      # Additional addons merged on top of defaults
      extra = optional(map(any), {})

      # VPC CNI environment tuning
      vpc_cni_config = optional(object({
        init = optional(object({
          env = optional(object({
            DISABLE_TCP_EARLY_DEMUX = optional(string, "true")
          }), {})
        }), {})
        env = optional(object({
          ENABLE_POD_ENI                    = optional(string, "true")
          POD_SECURITY_GROUP_ENFORCING_MODE = optional(string, "standard")
          ENABLE_PREFIX_DELEGATION          = optional(string, "true")
          WARM_PREFIX_TARGET                = optional(string, "1")
        }), {})
      }), {})
    }), {})

    node_groups = optional(object({
      # Defaults merged into every node group (same schema as groups entries)
      defaults = optional(map(any), {})

      # IAM policies attached to every node group's IAM role
      default_iam_policies = optional(map(string), {
        AmazonEBSCSIDriverPolicy           = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
        AmazonEC2ContainerRegistryReadOnly = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
        AmazonEKSWorkerNodePolicy          = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
        AmazonEKS_CNI_Policy               = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
        AmazonSSMManagedInstanceCore       = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
      })

      groups = optional(map(object({
        # Capacity
        capacity_type = optional(string, "ON_DEMAND") # "ON_DEMAND" | "SPOT"
        min_size      = optional(number, 1)
        max_size      = optional(number, 3)
        desired_size  = optional(number, 1)

        # Instance
        instance_types             = optional(list(string), ["m6i.large"])
        ami_type                   = optional(string, "AL2023_x86_64_STANDARD")
        use_custom_launch_template = optional(bool, true)

        # Storage
        disk_size = optional(number, 30)
        disk_type = optional(string, "gp3")

        # Scheduling
        labels                 = optional(map(string), {})
        tags                   = optional(map(string), {})
        use_additional_subnets = optional(bool, false) # place group in additional_subnet_ids instead of private
        taints = optional(map(object({
          key    = string
          value  = optional(string)
          effect = string # "NO_SCHEDULE" | "NO_EXECUTE" | "PREFER_NO_SCHEDULE"
        })), {})

        # Rolling updates (AWS requires exactly one of the two fields)
        update_config = optional(object({
          max_unavailable            = optional(number)
          max_unavailable_percentage = optional(number)
        }), { max_unavailable = 1 })

        # IAM
        iam_role_additional_policies = optional(map(string), {})

        # Instance metadata (IMDSv2 enforced by default; hop limit 1 blocks non-hostNetwork pods)
        metadata_options = optional(map(string), {
          http_endpoint               = "enabled"
          http_put_response_hop_limit = "1"
          http_tokens                 = "required"
        })
      })), {})
    }), {})

    karpenter = optional(object({
      enabled = optional(bool, true)

      # Controller identity
      namespace       = optional(string, "karpenter")
      service_account = optional(string, "karpenter")

      # SQS / EventBridge naming (defaults to computed values when null)
      queue_name       = optional(string, null)
      rule_name_prefix = optional(string, null) # max 20 chars

      # Node IAM
      create_spot_service_linked_role   = optional(bool, true)
      node_iam_role_additional_policies = optional(map(string), {})

      # Dedicated node group for the Karpenter controller pod
      controller_nodegroup = optional(object({
        enabled        = optional(bool, true)
        capacity_type  = optional(string, "ON_DEMAND")
        min_size       = optional(number, 1)
        max_size       = optional(number, 2)
        desired_size   = optional(number, 1)
        instance_types = optional(list(string), ["t3.small"])
        ami_type       = optional(string, "AL2023_x86_64_STANDARD")
        disk_size      = optional(number, 30)
        disk_type      = optional(string, "gp3")
        labels         = optional(map(string), { "karpenter.sh/controller" = "true" })
        taints = optional(map(object({
          key    = string
          value  = optional(string)
          effect = string
          })), {
          karpenter = {
            key    = "karpenter.sh/controller"
            value  = "true"
            effect = "NO_SCHEDULE"
          }
        })
      }), { enabled = true })
    }), { enabled = false })
  })

  default = { enabled = false }
}

# ******************************************************
#  RDS
# ******************************************************
variable "rds" {
  description = "RDS instance configuration. Set enabled = false to skip."

  type = object({
    enabled = optional(bool, false)

    # Naming
    db_name             = optional(string, null)
    identifier_override = optional(string, null)

    # Engine
    engine         = optional(string, "postgres")
    engine_version = optional(string, "17")

    # Instance
    instance_class        = optional(string, "db.m5.4xlarge")
    allocated_storage     = optional(number, 400)
    max_allocated_storage = optional(number, 1000)
    multi_az              = optional(bool, false)
    port                  = optional(number, 5432)

    # Credentials
    username                            = optional(string, "postgres")
    manage_master_user_password         = optional(bool, true)   # true = Secrets Manager managed (recommended)
    password_wo                         = optional(string, null) # write-only; only used when manage_master_user_password = false
    password_wo_version                 = optional(number, 1)    # increment to rotate a non-managed password
    enable_master_password_rotation     = optional(bool, true)
    master_password_rotation_days       = optional(number, 7)
    iam_database_authentication_enabled = optional(bool, true)

    # Maintenance & backups
    maintenance_window      = optional(string, "Mon:00:00-Mon:03:00")
    backup_retention_period = optional(number, 30)
    deletion_protection     = optional(bool, true)

    # Monitoring
    monitoring_interval          = optional(number, 60)
    create_monitoring_role       = optional(bool, true)
    monitoring_role_name         = optional(string, null)
    existing_monitoring_role_arn = optional(string, null)

    # Database Insights (formerly Performance Insights)
    # Standard mode retains 7 days free; advanced mode retains 15 months and is
    # billed per vCPU. Valid retention values: 7, 31 * n (n = 1..23), or 731.
    performance_insights_enabled          = optional(bool, false)
    performance_insights_retention_period = optional(number, 7)
    performance_insights_kms_key_id       = optional(string, null)
    database_insights_mode                = optional(string, null)

    # Parameters
    # NOTE: rds.force_ssl = 0 is a temporary workaround for binary issues with
    # SSL connections; remove once resolved.
    parameters = optional(list(object({
      name  = string
      value = string
    })), [{ name = "rds.force_ssl", value = "0" }])

    # Security group
    additional_allowed_cidr_blocks = optional(list(string), [])
  })

  default = { enabled = true }
}

# ******************************************************
#  Listener RDS
# ******************************************************
variable "listener_rds" {
  description = <<-EOT
    Dedicated RDS instance for the listener component. Set enabled = false to skip.

    Schema is identical to var.rds. The instance reuses the coprocessor DB's pod-side
    client security group (and therefore the same `network/rds-client` pod label), so
    no second SecurityGroupPolicy or pod label is introduced. When var.rds is disabled,
    this instance creates and manages its own client security group instead.

    db_name must be set and must differ from rds.db_name: security group names and the
    RDS identifier both derive from it, and security group names are unique per VPC.
  EOT

  type = object({
    enabled = optional(bool, false)

    # Naming
    db_name             = optional(string, null)
    identifier_override = optional(string, null)

    # Engine
    engine         = optional(string, "postgres")
    engine_version = optional(string, "17")

    # Instance
    instance_class        = optional(string, "db.m5.4xlarge")
    allocated_storage     = optional(number, 400)
    max_allocated_storage = optional(number, 1000)
    multi_az              = optional(bool, false)
    port                  = optional(number, 5432)

    # Credentials
    username                            = optional(string, "postgres")
    manage_master_user_password         = optional(bool, true)   # true = Secrets Manager managed (recommended)
    password_wo                         = optional(string, null) # write-only; only used when manage_master_user_password = false
    password_wo_version                 = optional(number, 1)    # increment to rotate a non-managed password
    enable_master_password_rotation     = optional(bool, true)
    master_password_rotation_days       = optional(number, 7)
    iam_database_authentication_enabled = optional(bool, true)

    # Maintenance & backups
    maintenance_window      = optional(string, "Mon:00:00-Mon:03:00")
    backup_retention_period = optional(number, 30)
    deletion_protection     = optional(bool, true)

    # Monitoring
    monitoring_interval          = optional(number, 60)
    create_monitoring_role       = optional(bool, true)
    monitoring_role_name         = optional(string, null)
    existing_monitoring_role_arn = optional(string, null)

    # Database Insights (formerly Performance Insights)
    # Standard mode retains 7 days free; advanced mode retains 15 months and is
    # billed per vCPU. Valid retention values: 7, 31 * n (n = 1..23), or 731.
    performance_insights_enabled          = optional(bool, false)
    performance_insights_retention_period = optional(number, 7)
    performance_insights_kms_key_id       = optional(string, null)
    database_insights_mode                = optional(string, null)

    # Parameters
    # NOTE: rds.force_ssl = 0 is a temporary workaround for binary issues with
    # SSL connections; remove once resolved.
    parameters = optional(list(object({
      name  = string
      value = string
    })), [{ name = "rds.force_ssl", value = "0" }])

    # Security group
    additional_allowed_cidr_blocks = optional(list(string), [])
  })

  default = { enabled = false }

  validation {
    condition = (
      !var.listener_rds.enabled
      || (
        var.listener_rds.db_name != null
        && var.listener_rds.db_name != try(var.rds.db_name, null)
      )
    )
    error_message = "listener_rds.db_name must be set and must differ from rds.db_name: security group names and the RDS identifier derive from db_name, and security group names must be unique per VPC."
  }
}

# ******************************************************
#  ElastiCache
# ******************************************************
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
    replication_group_id = optional(string, null)

    # Engine
    engine         = optional(string, "valkey")
    engine_version = optional(string, "7.2")

    # Instance
    node_type            = optional(string, "cache.r7g.large")
    num_cache_clusters   = optional(number, 3)
    port                 = optional(number, 6379)
    data_tiering_enabled = optional(bool, false)

    # High availability
    multi_az_enabled           = optional(bool, true)
    automatic_failover_enabled = optional(bool, true)

    # Encryption
    at_rest_encryption_enabled = optional(bool, true)
    transit_encryption_enabled = optional(bool, true)

    # Auth
    # NOTE: stored in state until AWS provider supports write-only auth_token_wo
    # https://github.com/hashicorp/terraform-provider-aws/pull/44260
    auth_token = optional(string, null)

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

    # RBAC with IAM authentication. Creates an ElastiCache user authenticating
    # via IAM, puts it in a user group and attaches that group to the
    # replication group (in-place, the cluster is never replaced). Pods mint a
    # short-lived token from their IRSA role, so no password exists in state,
    # Secrets Manager or a Kubernetes Secret.
    #
    # Attaching a group switches the cluster to RBAC, so every connection is
    # then resolved against a user. default_user is what a client that does not
    # authenticate gets; its defaults reproduce today's open access so existing
    # clients keep working while they migrate.
    iam_auth = optional(object({
      enabled = optional(bool, false)

      # Reuse an existing user group instead of creating one. When set, neither
      # the group nor its default user are managed here; the group must use the
      # Redis engine.
      existing_user_group_id = optional(string, null)

      # ID of the user group created when existing_user_group_id is null.
      user_group_id = optional(string, null) # defaults to "{replication_group_id}-users"

      # The IAM-authenticated user. ElastiCache requires user_name == user_id in
      # IAM mode, so one name drives both.
      user_name = optional(string, null) # defaults to "{replication_group_id}-iam"

      # ACL for the IAM user. The default grants unrestricted data-plane access,
      # matching what clients hold today; narrow it per workload once the
      # command set in use is known.
      access_string = optional(string, "on ~* &* +@all")

      # Default user of the group created here. RBAC requires every group to
      # contain a user named "default"; it is always no-password-required.
      # "open" keeps unauthenticated clients working during the migration;
      # "disabled" ("off -@all") leaves the IAM user as the only way in.
      default_user = optional(object({
        user_id = optional(string, null) # defaults to "{replication_group_id}-default"
        access  = optional(string, "open")
      }), {})
    }), {})

    # Kubernetes ExternalName Service publishing the primary endpoint as
    # <name>.<namespace>.svc.cluster.local. One Service per namespace, each with
    # its own name, annotations and labels merged over the baseline; the
    # namespaces must already exist (see modules/k8s-coprocessor-deps).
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

# ******************************************************
#  S3
# ******************************************************
variable "s3" {
  description = <<-EOT
    S3 configuration.

    - buckets: Map of S3 buckets to create.
      The map key is a short logical name (e.g. "coprocessor", "raw-data").
      Each entry defines configuration and behavior for that bucket.
  EOT

  type = object({
    buckets = map(object({
      # Human-readable description (used for tagging)
      purpose = optional(string, "coprocessor-storage")

      # Override the computed bucket name (use when importing a pre-existing bucket)
      name_override = optional(string, null)

      # Allow deletion even if objects exist
      force_destroy = optional(bool, false)

      # Enable object versioning
      versioning = optional(bool, true)

      # Preconfigured bundle of public_access + cors + policy_statements.
      # When set, these three fields MUST be left unset. Allowed values:
      #   - "public": bucket is publicly readable, CORS open, with PublicRead + ZamaList policy statements.
      preconfigured_bucket_access_profile = optional(string, null)

      # Public access configuration. Leave unset when preconfigured_bucket_access_profile is set.
      public_access = optional(object({
        enabled = bool
      }), null)

      # CORS configuration. Leave unset when preconfigured_bucket_access_profile is set.
      cors = optional(object({
        enabled         = bool
        allowed_origins = list(string)
        allowed_methods = list(string)
        allowed_headers = list(string)
        expose_headers  = list(string)
      }), null)

      # CloudFront distribution
      cloudfront = optional(object({
        enabled                   = optional(bool, false)
        price_class               = optional(string, "PriceClass_All")
        compress                  = optional(bool, true)
        viewer_protocol_policy    = optional(string, "redirect-to-https")
        allowed_methods           = optional(list(string), ["GET", "HEAD"])
        cached_methods            = optional(list(string), ["GET", "HEAD"])
        cache_policy_id           = optional(string, "658327ea-f89d-4fab-a63d-7e88639e58f6") # AWS managed CachingOptimized
        geo_restriction_type      = optional(string, "none")
        geo_restriction_locations = optional(list(string), [])
        aliases                   = optional(list(string), [])       # custom hostnames (CNAMEs) for the distribution; requires acm_certificate_arn
        acm_certificate_arn       = optional(string, null)           # if set, used instead of default CloudFront certificate
        ssl_support_method        = optional(string, "sni-only")     # only relevant when acm_certificate_arn is set
        minimum_protocol_version  = optional(string, "TLSv1.2_2021") # only relevant when acm_certificate_arn is set
      }), { enabled = false })

      # Bucket policies. Leave unset when preconfigured_bucket_access_profile is set.
      policy_statements = optional(list(object({
        sid        = string
        effect     = string
        principals = map(list(string))
        actions    = list(string)
        resources  = list(string)
        conditions = optional(list(object({
          test     = string
          variable = string
          values   = list(string)
        })), [])
      })), null)
    }))
  })

  default = { buckets = {} }

  validation {
    condition     = length(var.s3.buckets) > 0
    error_message = "s3.buckets must contain at least one bucket definition."
  }

  validation {
    condition = alltrue([
      for k, v in var.s3.buckets :
      v.preconfigured_bucket_access_profile == null
      || contains(["public"], v.preconfigured_bucket_access_profile)
    ])
    error_message = "preconfigured_bucket_access_profile must be one of: \"public\" (or null/unset)."
  }

  validation {
    condition = alltrue([
      for k, v in var.s3.buckets :
      v.preconfigured_bucket_access_profile == null
      || (v.public_access == null && v.cors == null && v.policy_statements == null)
    ])
    error_message = "When preconfigured_bucket_access_profile is set, public_access, cors, and policy_statements must be left unset. Use either the profile or explicit fields, not both."
  }
}

# ******************************************************
#  KMS
# ******************************************************
variable "kms" {
  description = <<-EOT
    Coprocessor KMS keypair configuration.

    Creates an asymmetric AWS KMS key (ECC_SECG_P256K1, SIGN_VERIFY) with
    EXTERNAL origin so an Ethereum secp256k1 private key can be imported,
    plus an alias `alias/<partner_name>-<environment>-coprocessor-keypair`.

    Cross-account deployments are handled out-of-band: invoke the kms
    submodule directly with an AWS provider configured for the target
    account. The root module always creates the key in the same account
    as the rest of the infrastructure.
  EOT

  type = object({
    enabled                 = optional(bool, false)
    consumer_role_arns      = optional(list(string), [])
    deletion_window_in_days = optional(number, 30)
    tags                    = optional(map(string), {})
  })

  default = { enabled = false }
}

# ******************************************************
#  k8s Coprocessor Dependencies
# ******************************************************
variable "k8s_coprocessor_deps" {
  description = "Kubernetes coprocessor resource configuration (namespaces, service accounts, storage classes, ExternalName services)."
  type = object({
    enabled = optional(bool, false)

    default_namespace = optional(string, "coproc")

    # Optional per-chain overrides; null selects the environment default in k8s-coprocessor-deps.
    # Testnet/mainnet defaults are MOCK heights and must be replaced before rollout.
    branch_activation_blocks = optional(object({
      ethereum = optional(number, null)
      polygon  = optional(number, null)
    }), {})

    # Namespaces
    namespaces = optional(map(object({
      enabled     = optional(bool, true)
      labels      = optional(map(string), {})
      annotations = optional(map(string), {})
    })), {})

    # Service accounts — built-in toggles + custom extras.
    service_accounts = optional(object({
      # coprocessor: legacy IRSA role with S3 access (s3:*Object + s3:ListBucket).
      coprocessor = optional(object({
        enabled       = optional(bool, false)
        s3_bucket_key = optional(string, "coprocessor")
        # Grant elasticache:Connect so the pod authenticates to ElastiCache with
        # an IAM token instead of a password. Requires elasticache.iam_auth.enabled.
        # All clients share one IAM user, but each signs with its own service
        # account's role: set this on every service account whose pods connect,
        # e.g. via extra when the listener and consumer use different ones.
        elasticache_access = optional(bool, false)
      }), {})

      # sns_worker: IRSA role with ciphertext bucket read/write access.
      # KMS signing for v0.14 ciphertext attestations is enabled by default.
      sns_worker = optional(object({
        enabled        = optional(bool, true)
        s3_bucket_key  = optional(string, "coprocessor")
        kms_key_access = optional(bool, true)
      }), {})

      # db_admin: RDS master secrets and read-only access to explicit source buckets.
      # No KMS permissions. Null selects the mainnet/testnet bootstrap bucket for var.environment.
      db_admin = optional(object({
        enabled            = optional(bool, true)
        source_bucket_arns = optional(set(string), null)
      }), {})

      # tx_sender: IRSA role with KMS Sign/Verify on the coprocessor keypair.
      # Set kms_key_access = false to omit the KMS policy (e.g. when the key lives in another account).
      tx_sender = optional(object({
        enabled        = optional(bool, true)
        kms_key_access = optional(bool, true)
      }), {})

      # s3_migrate: IRSA role in coproc-admin for a one-off bulk copy of an
      # existing ciphertext corpus into the coprocessor bucket.
      s3_migrate = optional(object({
        enabled       = optional(bool, false)
        s3_bucket_key = optional(string, "coprocessor")
      }), {})

      # Additional service accounts. An entry with the same key as a built-in overrides it, except db-admin.
      extra = optional(map(object({
        name                   = string
        namespace              = optional(string, null)
        iam_role_name_override = optional(string, null)
        s3_bucket_access = optional(map(object({
          actions = list(string)
        })), {})
        rds_master_secret_access = optional(bool, false)
        kms_key_access           = optional(bool, false)
        elasticache_access       = optional(bool, false)
        iam_policy_statements = optional(list(object({
          sid       = optional(string, "")
          effect    = string
          actions   = list(string)
          resources = list(string)
          conditions = optional(list(object({
            test     = string
            variable = string
            values   = list(string)
          })), [])
        })), [])
        labels      = optional(map(string), {})
        annotations = optional(map(string), {})
      })), {})
    }), {})

    # Storage classes — built-in toggles + custom extras.
    storage_classes = optional(object({
      # gp3: encrypted EBS gp3, WaitForFirstConsumer, set as cluster default.
      gp3 = optional(object({
        enabled = optional(bool, true)
      }), {})

      # Additional storage classes. An entry with the same key as a built-in overrides it.
      extra = optional(map(object({
        provisioner            = string
        reclaim_policy         = optional(string, "Delete")
        volume_binding_mode    = optional(string, "WaitForFirstConsumer")
        allow_volume_expansion = optional(bool, true)
        parameters             = optional(map(string), {})
        annotations            = optional(map(string), {})
        labels                 = optional(map(string), {})
      })), {})
    }), {})

    # ConfigMaps published for the coprocessor components.
    #
    # Both default to enabled, matching the behaviour before these toggles
    # existed. Turn them off to use this module for a narrower slice — e.g. a
    # stack that only declares an ExternalName service — without claiming
    # ConfigMaps another deployment owns.
    config_maps = optional(object({
      # db-admin-config in coproc-admin: RDS/listener master secret ARNs, KMS key, migrate bucket.
      db_admin = optional(object({
        enabled = optional(bool, true)
      }), {})

      # coprocessor-config, one per namespace: DB endpoints and the coprocessor bucket.
      coprocessor = optional(object({
        enabled    = optional(bool, true)
        namespaces = optional(list(string), ["coproc", "eth-blockchain", "gw-blockchain", "polygon-blockchain", "bnb-blockchain"])
      }), {})
    }), {})

    # ExternalName services — map key becomes the Service name.
    # When endpoint is omitted the root module resolves it from the matching module output (see local.module_endpoints).
    external_name_services = optional(map(object({
      enabled     = optional(bool, true)
      endpoint    = optional(string, null)
      namespace   = optional(string, null)
      annotations = optional(map(string), {})
    })), {})

    # SecurityGroupPolicy resources for EKS Security Groups for Pods (SGP).
    # The CRD is installed automatically by EKS via the VPC Resource Controller.
    # Pods opt in by carrying the matching label on their pod template.
    security_group_policies = optional(object({
      # rds_client: built-in policy that attaches the rds-client SG to any pod
      # carrying the configured label. Created once per listed namespace.
      rds_client = optional(object({
        enabled = optional(bool, true)
        namespaces = optional(list(string), [
          "coproc-admin", "coproc", "gw-blockchain", "eth-blockchain", "polygon-blockchain", "monitoring"
        ])
        pod_label_key   = optional(string, "network/rds-client")
        pod_label_value = optional(string, "true")
      }), {})

      # listener_rds_client: same shape as rds_client, but for the dedicated
      # listener database. A separate SG and a separate label mean a pod reaches
      # only the database whose label it carries; a pod needing both (db-admin,
      # exporters scraping both) must carry both labels.
      #
      # Namespaces default to the *-blockchain namespaces (one listener per
      # blockchain), plus coproc-admin so db-admin can administer the database
      # whose master secret it holds, and monitoring for exporters. Deliberately
      # excludes coproc: keeping the coprocessor out of the listener DB is the
      # isolation this separate SG exists to provide.
      # Defaults to false, mirroring listener_rds.enabled: enable it alongside the
      # listener database, and supply listener_rds_client_security_group_id with it.
      listener_rds_client = optional(object({
        enabled = optional(bool, false)
        namespaces = optional(list(string), [
          "eth-blockchain", "polygon-blockchain", "gw-blockchain", "coproc-admin", "monitoring"
        ])
        pod_label_key   = optional(string, "network/listener-rds-client")
        pod_label_value = optional(string, "true")
      }), {})

      # Custom SecurityGroupPolicy resources beyond the built-ins.
      extra = optional(map(object({
        namespace          = string
        pod_selector       = map(string)
        security_group_ids = list(string)
      })), {})
    }), {})
  })
  default = { enabled = false }

  validation {
    condition = (
      !var.k8s_coprocessor_deps.enabled || !var.k8s_coprocessor_deps.service_accounts.db_admin.enabled ||
      (var.k8s_coprocessor_deps.service_accounts.db_admin.source_bucket_arns == null
        ? contains(["mainnet", "testnet"], var.environment)
      : length(var.k8s_coprocessor_deps.service_accounts.db_admin.source_bucket_arns) > 0)
    )
    error_message = "Enabled db-admin requires environment mainnet/testnet for the default bootstrap bucket, or a nonempty explicit db_admin.source_bucket_arns override."
  }

  validation {
    condition = var.k8s_coprocessor_deps.service_accounts.db_admin.source_bucket_arns == null ? true : alltrue([
      for arn in var.k8s_coprocessor_deps.service_accounts.db_admin.source_bucket_arns :
      can(regex("^arn:aws(-[a-z0-9-]+)?:s3:::[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", arn))
    ])
    error_message = "db_admin.source_bucket_arns must contain S3 bucket ARNs without wildcards, object paths, or prefixes (for example arn:aws:s3:::bootstrap-data)."
  }

  # Reserve the built-in identity so extra cannot restore wildcard S3 or KMS access.
  validation {
    condition = !var.k8s_coprocessor_deps.enabled || alltrue([
      for key, account in var.k8s_coprocessor_deps.service_accounts.extra :
      key != "db-admin" && !(account.name == "db-admin" && coalesce(account.namespace, var.k8s_coprocessor_deps.default_namespace) == "coproc-admin")
    ])
    error_message = "The db-admin key and coproc-admin/db-admin identity are reserved; configure service_accounts.db_admin instead of overriding it through extra."
  }

  # Signing roles use stable names shared with the root KMS key policy.
  validation {
    condition = alltrue([
      for key, account in var.k8s_coprocessor_deps.service_accounts.extra :
      !contains(["tx-sender", "sns-worker"], key) || account.iam_role_name_override == null
    ])
    error_message = "iam_role_name_override is not supported for tx-sender or sns-worker; their IAM roles use <key>-<partner_name>-<environment>."
  }

  validation {
    condition = alltrue([
      for height in [var.k8s_coprocessor_deps.branch_activation_blocks.ethereum, var.k8s_coprocessor_deps.branch_activation_blocks.polygon] :
      height == null ? true : height >= 0 && height == floor(height) && height <= 18446744073709551615
    ])
    error_message = "Branch activation heights must be non-negative integers fitting in uint64, or null."
  }

}

# ******************************************************
#  k8s System Charts
# ******************************************************
variable "k8s_system_charts" {
  description = "Kubernetes system-level applications to deploy via Helm."
  type = object({
    enabled = optional(bool, false)

    # Toggle built-in applications on/off. See modules/k8s-system-charts for full docs.
    defaults = optional(object({
      karpenter_nodepools = optional(object({
        enabled = optional(bool, true)
        gpu = optional(object({
          enabled          = optional(bool, false)
          node_count       = optional(number, 1)
          capacity_type    = optional(string, "on-demand")
          sharing_strategy = optional(string, "mig")
          sharing_replicas = optional(number, 3)
        }), {})
      }), {})
      prometheus_operator_crds = optional(object({
        enabled    = optional(bool, true)
        repository = optional(string, "https://prometheus-community.github.io/helm-charts")
        chart      = optional(string, "prometheus-operator-crds")
        version    = optional(string, "28.0.1")
      }), {})
      metrics_server = optional(object({
        enabled    = optional(bool, true)
        repository = optional(string, "https://kubernetes-sigs.github.io/metrics-server")
        chart      = optional(string, "metrics-server")
        version    = optional(string, "3.13.0")
        image_tag  = optional(string, "v0.8.0")
        values     = optional(string, "")
      }), {})
      karpenter = optional(object({
        enabled              = optional(bool, true)
        repository           = optional(string, "oci://public.ecr.aws/karpenter")
        chart                = optional(string, "karpenter")
        version              = optional(string, "1.11.0")
        controller_image_tag = optional(string, "v1.11.0")
        values               = optional(string, "")
      }), {})
      k8s_monitoring = optional(object({
        enabled                  = optional(bool, false)
        repository               = optional(string, "https://grafana.github.io/helm-charts")
        chart                    = optional(string, "k8s-monitoring")
        version                  = optional(string, "4.0.1")
        prometheus_url           = optional(string, "")
        loki_url                 = optional(string, "")
        otlp_url                 = optional(string, "")
        alloy_operator_image_tag = optional(string, "v0.5.3")
        alloy_image_tag          = optional(string, "v1.15.0")
        node_exporter_image_tag  = optional(string, "v1.11.0")
        values                   = optional(string, "")
      }), {})
      prometheus_rds_exporter = optional(object({
        enabled    = optional(bool, false)
        repository = optional(string, "oci://public.ecr.aws/qonto")
        chart      = optional(string, "prometheus-rds-exporter-chart")
        version    = optional(string, "0.16.0")
        values     = optional(string, "")
      }), {})
      prometheus_postgres_exporter = optional(object({
        enabled    = optional(bool, false)
        repository = optional(string, "https://prometheus-community.github.io/helm-charts")
        chart      = optional(string, "prometheus-postgres-exporter")
        version    = optional(string, "7.3.0")
        image_tag  = optional(string, "v0.19.1")
        values     = optional(string, "")
      }), {})
      coprocessor_sql_exporter = optional(object({
        enabled    = optional(bool, false)
        repository = optional(string, "oci://hub.zama.org/zama-protocol/zama.ai")
        chart      = optional(string, "fhevm-sql-exporter")
        version    = optional(string, "2.0.0")
        image_tag  = optional(string, "0.23.0")
        values     = optional(string, "")
      }), {})
    }), {})

    # Additional custom applications. An entry with the same key as a built-in overrides it.
    extra = optional(map(object({
      namespace = object({
        name   = string
        create = optional(bool, false)
      })
      service_account = optional(object({
        create      = optional(bool, false)
        name        = optional(string, null)
        labels      = optional(map(string), {})
        annotations = optional(map(string), {})
      }), null)
      irsa = optional(object({
        enabled   = optional(bool, false)
        role_name = optional(string, null)
        policy_statements = optional(list(object({
          sid       = optional(string, "")
          effect    = string
          actions   = list(string)
          resources = list(string)
        })), [])
      }), { enabled = false })
      helm_chart = optional(object({
        enabled          = optional(bool, true)
        repository       = string
        chart            = string
        version          = string
        values           = optional(string, "")
        set              = optional(map(string), {})
        crd_chart        = optional(bool, false)
        create_namespace = optional(bool, false)
        atomic           = optional(bool, true)
        wait             = optional(bool, true)
        timeout          = optional(number, 300)
      }), null)
      additional_manifests = optional(object({
        enabled   = optional(bool, false)
        manifests = optional(map(string), {})
      }), { enabled = false })
    })), {})
  })
  default = { enabled = false }

  validation {
    condition     = contains(["mig", "mps", "time-slicing"], var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_strategy)
    error_message = "k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_strategy must be one of: mig, mps, time-slicing."
  }

  validation {
    condition     = var.k8s_system_charts.defaults.karpenter_nodepools.gpu.node_count >= 1 && floor(var.k8s_system_charts.defaults.karpenter_nodepools.gpu.node_count) == var.k8s_system_charts.defaults.karpenter_nodepools.gpu.node_count
    error_message = "k8s_system_charts.defaults.karpenter_nodepools.gpu.node_count must be a positive whole number."
  }

  validation {
    condition     = contains(["on-demand", "spot", "reserved"], var.k8s_system_charts.defaults.karpenter_nodepools.gpu.capacity_type)
    error_message = "k8s_system_charts.defaults.karpenter_nodepools.gpu.capacity_type must be one of: on-demand, spot, reserved."
  }

  validation {
    condition = (
      var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_strategy == "mig"
      ? contains([1, 2, 3, 4, 7], var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas)
      : var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_strategy == "mps"
      ? var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas >= 2 && var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas <= 48 && floor(var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas) == var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas
      : var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas >= 2 && floor(var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas) == var.k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas
    )
    error_message = "k8s_system_charts.defaults.karpenter_nodepools.gpu.sharing_replicas must be a supported MIG partition count (1, 2, 3, 4, or 7), an MPS count from 2 to 48, or a time-slicing count of at least 2."
  }
}
