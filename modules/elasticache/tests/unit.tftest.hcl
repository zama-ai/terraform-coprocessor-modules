mock_provider "aws" {}

mock_provider "kubernetes" {}

# Shared defaults across all runs.
variables {
  partner_name               = "acme"
  environment                = "mainnet"
  vpc_id                     = "vpc-00000000000000000"
  private_subnet_ids         = ["subnet-aaaaaaaaaaaaaaaa1", "subnet-aaaaaaaaaaaaaaaa2"]
  private_subnet_cidr_blocks = ["10.0.0.0/24", "10.0.1.0/24"]
}

# =============================================================================
#  enabled = false
# =============================================================================

run "disabled_creates_no_child_modules" {
  command = plan

  variables {
    elasticache = { enabled = false }
  }

  assert {
    condition     = length(module.elasticache) == 0
    error_message = "ElastiCache module must not be created when elasticache.enabled = false."
  }
}

run "disabled_outputs_all_null" {
  command = apply

  variables {
    elasticache = { enabled = false }
  }

  assert {
    condition     = output.replication_group_id == null
    error_message = "replication_group_id must be null when elasticache.enabled = false."
  }

  assert {
    condition     = output.replication_group_arn == null
    error_message = "replication_group_arn must be null when elasticache.enabled = false."
  }

  assert {
    condition     = output.primary_endpoint_address == null
    error_message = "primary_endpoint_address must be null when elasticache.enabled = false."
  }

  assert {
    condition     = output.reader_endpoint_address == null
    error_message = "reader_endpoint_address must be null when elasticache.enabled = false."
  }

  assert {
    condition     = output.port == null
    error_message = "port must be null when elasticache.enabled = false."
  }

  assert {
    condition     = output.connection_scheme == null
    error_message = "connection_scheme must be null when elasticache.enabled = false."
  }

  assert {
    condition     = output.security_group_id == null
    error_message = "security_group_id must be null when elasticache.enabled = false."
  }
}

# =============================================================================
#  enabled = true (testnet profile — no data tiering)
# =============================================================================

run "enabled_creates_elasticache_module" {
  command = plan

  variables {
    elasticache = {
      enabled = true
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be created when elasticache.enabled = true."
  }
}

run "enabled_outputs_all_non_null" {
  command = apply

  variables {
    elasticache = {
      enabled = true
    }
  }

  assert {
    condition     = output.replication_group_id != null
    error_message = "replication_group_id must be non-null when elasticache.enabled = true."
  }

  assert {
    condition     = output.replication_group_arn != null
    error_message = "replication_group_arn must be non-null when elasticache.enabled = true."
  }

  assert {
    condition     = output.security_group_id != null
    error_message = "security_group_id must be non-null when elasticache.enabled = true."
  }

  assert {
    condition     = output.connection_scheme == "rediss"
    error_message = "Secure defaults must expose the rediss connection scheme."
  }
}

# =============================================================================
#  Security contract and temporary shadow compatibility
# =============================================================================

run "secure_defaults_require_tls_and_at_rest_encryption" {
  command = plan

  variables {
    elasticache = {
      enabled = true
    }
  }

  assert {
    condition     = var.elasticache.at_rest_encryption_enabled
    error_message = "At-rest encryption must be enabled by default."
  }

  assert {
    condition     = var.elasticache.transit_encryption_enabled
    error_message = "Transit encryption must be enabled by default."
  }
}

run "plaintext_shadow_profile_is_explicit_and_unauthenticated" {
  command = apply

  variables {
    elasticache = {
      enabled                        = true
      engine                         = "redis"
      engine_version                 = "7.1"
      at_rest_encryption_enabled     = true
      transit_encryption_enabled     = false
      snapshot_retention_limit       = 7
      additional_allowed_cidr_blocks = []
    }
  }

  assert {
    condition     = output.connection_scheme == "redis"
    error_message = "The temporary plaintext shadow profile must expose the redis connection scheme."
  }

  assert {
    condition     = var.elasticache.at_rest_encryption_enabled
    error_message = "The temporary shadow profile must retain at-rest encryption."
  }
}

# =============================================================================
#  Data tiering with r6gd (data-tiered sizing example)
# =============================================================================

run "data_tiering_with_r6gd_plans_without_error" {
  command = plan

  variables {
    elasticache = {
      enabled              = true
      node_type            = "cache.r6gd.xlarge"
      data_tiering_enabled = true
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be created with data tiering on r6gd instance."
  }
}

# =============================================================================
#  Data tiering validation — non-r6gd must fail
# =============================================================================

run "data_tiering_with_non_r6gd_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled              = true
      node_type            = "cache.r7g.large"
      data_tiering_enabled = true
    }
  }

  expect_failures = [var.elasticache]
}

run "r6gd_without_data_tiering_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled              = true
      node_type            = "cache.r6gd.xlarge"
      data_tiering_enabled = false
    }
  }

  expect_failures = [var.elasticache]
}

# =============================================================================
#  No data tiering — in-memory sizing example
# =============================================================================

run "no_data_tiering_with_r7g_plans_without_error" {
  command = plan

  variables {
    elasticache = {
      enabled              = true
      node_type            = "cache.r7g.large"
      data_tiering_enabled = false
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be created with r7g.large and no data tiering."
  }
}

# =============================================================================
#  HA configuration
# =============================================================================

run "ha_with_three_clusters_plans_without_error" {
  command = plan

  variables {
    elasticache = {
      enabled                    = true
      num_cache_clusters         = 3
      multi_az_enabled           = true
      automatic_failover_enabled = true
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be created with HA configuration."
  }
}

# =============================================================================
#  Failover validation — num_cache_clusters < 2 must fail
# =============================================================================

run "failover_with_single_cluster_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled                    = true
      num_cache_clusters         = 1
      automatic_failover_enabled = true
    }
  }

  expect_failures = [var.elasticache]
}

run "multi_az_without_failover_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled                    = true
      num_cache_clusters         = 3
      multi_az_enabled           = true
      automatic_failover_enabled = false
    }
  }

  expect_failures = [var.elasticache]
}

run "single_cluster_without_ha_plans_without_error" {
  command = plan

  variables {
    elasticache = {
      enabled                    = true
      num_cache_clusters         = 1
      multi_az_enabled           = false
      automatic_failover_enabled = false
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "A single cache cluster must be allowed when Multi-AZ and automatic failover are both disabled."
  }
}

# =============================================================================
#  Identifier override
# =============================================================================

run "identifier_override_is_accepted" {
  command = plan

  variables {
    elasticache = {
      enabled              = true
      replication_group_id = "custom-redis-id"
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be created when replication_group_id override is set."
  }
}

# =============================================================================
#  Custom engine version
# =============================================================================

run "custom_engine_version_plans_without_error" {
  command = plan

  variables {
    elasticache = {
      enabled        = true
      engine         = "valkey"
      engine_version = "8.0"
    }
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be planned with custom engine version."
  }
}

# =============================================================================
#  EKS discovery (cluster_name set, explicit networking omitted)
# =============================================================================

run "cluster_name_discovers_networking" {
  command = plan

  variables {
    cluster_name               = "disc-cluster"
    vpc_id                     = null
    private_subnet_ids         = []
    private_subnet_cidr_blocks = []
    elasticache                = { enabled = true }
  }

  override_data {
    target = data.aws_eks_cluster.cluster[0]
    values = {
      vpc_config = [{
        vpc_id     = "vpc-discovered000001"
        subnet_ids = ["subnet-disc-a", "subnet-disc-b"]
      }]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_subnets["subnet-disc-a"]
    values = {
      map_public_ip_on_launch = false
      cidr_block              = "10.9.0.0/24"
    }
  }

  override_data {
    target = data.aws_subnet.cluster_subnets["subnet-disc-b"]
    values = {
      map_public_ip_on_launch = false
      cidr_block              = "10.9.1.0/24"
    }
  }

  assert {
    condition     = output.vpc_id == "vpc-discovered000001"
    error_message = "vpc_id must be discovered from the EKS cluster when cluster_name is set."
  }

  assert {
    condition     = length(module.elasticache) == 1
    error_message = "ElastiCache module must be created when networking is discovered from cluster_name."
  }
}

run "discovery_excludes_public_subnets" {
  command = plan

  variables {
    cluster_name               = "disc-cluster"
    vpc_id                     = null
    private_subnet_ids         = []
    private_subnet_cidr_blocks = []
    elasticache                = { enabled = true }
  }

  override_data {
    target = data.aws_eks_cluster.cluster[0]
    values = {
      vpc_config = [{
        vpc_id     = "vpc-mixed0000000001"
        subnet_ids = ["subnet-priv-1", "subnet-priv-2", "subnet-pub-1"]
      }]
    }
  }

  override_data {
    target = data.aws_subnet.cluster_subnets["subnet-priv-1"]
    values = { map_public_ip_on_launch = false, cidr_block = "10.1.0.0/24" }
  }
  override_data {
    target = data.aws_subnet.cluster_subnets["subnet-priv-2"]
    values = { map_public_ip_on_launch = false, cidr_block = "10.1.1.0/24" }
  }
  override_data {
    target = data.aws_subnet.cluster_subnets["subnet-pub-1"]
    values = { map_public_ip_on_launch = true, cidr_block = "10.1.2.0/24" }
  }

  assert {
    condition     = length(output.private_subnet_ids) == 2
    error_message = "Public subnets (map_public_ip_on_launch = true) must be excluded from discovered private subnets."
  }

  assert {
    condition     = !contains(output.private_subnet_ids, "subnet-pub-1")
    error_message = "The public subnet must not appear in the discovered private subnet list."
  }
}

run "additional_workload_cidrs_are_merged_into_ingress" {
  command = plan

  variables {
    elasticache = {
      enabled                        = true
      additional_allowed_cidr_blocks = ["10.20.0.0/20"]
    }
  }

  assert {
    condition     = contains(local.all_allowed_cidrs, "10.0.0.0/24") && contains(local.all_allowed_cidrs, "10.20.0.0/20")
    error_message = "ElastiCache ingress must include both private subnet CIDRs and explicitly supplied workload CIDRs."
  }
}

run "auth_token_without_transit_encryption_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled                    = true
      transit_encryption_enabled = false
      auth_token                 = "some-secret-token-value"
    }
  }

  expect_failures = [var.elasticache]
}

run "disabled_without_networking_does_not_error" {
  command = plan

  variables {
    cluster_name               = null
    vpc_id                     = null
    private_subnet_ids         = []
    private_subnet_cidr_blocks = []
    elasticache                = { enabled = false }
  }

  assert {
    condition     = output.vpc_id == null
    error_message = "vpc_id must resolve to null (not error) when disabled with no networking inputs."
  }
}

run "explicit_vpc_overrides_discovery" {
  command = plan

  variables {
    cluster_name = "disc-cluster"
    # vpc_id / subnets inherited from shared defaults (explicit) — must win
    elasticache = { enabled = true }
  }

  override_data {
    target = data.aws_eks_cluster.cluster[0]
    values = {
      vpc_config = [{
        vpc_id     = "vpc-discovered000001"
        subnet_ids = []
      }]
    }
  }

  assert {
    condition     = output.vpc_id == "vpc-00000000000000000"
    error_message = "Explicit vpc_id must take precedence over the value discovered from cluster_name."
  }
}

# =============================================================================
#  Kubernetes ExternalName Service
# =============================================================================

run "k8s_service_disabled_by_default" {
  command = plan

  variables {
    elasticache = { enabled = true }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 0
    error_message = "No ExternalName Service must be created when elasticache.k8s_service is omitted."
  }

  assert {
    condition     = output.k8s_service_fqdns == {}
    error_message = "k8s_service_fqdns must be an empty map when the ExternalName Service is disabled."
  }
}

run "k8s_service_not_created_when_elasticache_disabled" {
  command = plan

  variables {
    elasticache = {
      enabled     = false
      k8s_service = { enabled = false, namespaces = { "coproc" = {} } }
    }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 0
    error_message = "No ExternalName Service must be created when elasticache.enabled = false."
  }
}

run "k8s_service_creates_one_service_per_namespace" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      k8s_service = {
        enabled = true
        namespaces = {
          "coproc"         = {}
          "eth-blockchain" = {}
          "gw-blockchain"  = {}
        }
      }
    }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 3
    error_message = "One ExternalName Service must be created per entry in k8s_service.namespaces."
  }

  assert {
    condition     = toset(keys(kubernetes_service.external_name)) == toset(["coproc", "eth-blockchain", "gw-blockchain"])
    error_message = "ExternalName Services must be keyed by namespace so adding a namespace never re-creates the others."
  }

  assert {
    condition     = kubernetes_service.external_name["eth-blockchain"].metadata[0].namespace == "eth-blockchain"
    error_message = "Each ExternalName Service must land in the namespace it is keyed by."
  }

  assert {
    condition     = output.k8s_service_fqdns["gw-blockchain"] == "redis.gw-blockchain.svc.cluster.local"
    error_message = "k8s_service_fqdns must expose the in-cluster DNS name of every created Service."
  }
}

run "k8s_service_defaults_to_redis_in_coproc" {
  command = plan

  variables {
    elasticache = {
      enabled     = true
      k8s_service = { enabled = true }
    }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 1
    error_message = "k8s_service must default to a single namespace."
  }

  assert {
    condition     = kubernetes_service.external_name["coproc"].metadata[0].name == "redis"
    error_message = "The ExternalName Service must default to the name \"redis\"."
  }

  assert {
    condition     = kubernetes_service.external_name["coproc"].spec[0].type == "ExternalName"
    error_message = "The Service type must be ExternalName."
  }
}

run "k8s_service_baseline_applies_to_every_namespace" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      k8s_service = {
        enabled     = true
        name        = "listener-broker"
        annotations = { "app.kubernetes.io/managed-by" = "terraform" }
        labels      = { "app.kubernetes.io/component" = "cache" }
        namespaces = {
          "coproc"         = {}
          "eth-blockchain" = {}
        }
      }
    }
  }

  assert {
    condition = kubernetes_service.external_name["coproc"].metadata[0].annotations == tomap({
      "app.kubernetes.io/managed-by" = "terraform"
    })
    error_message = "Baseline annotations must apply to a namespace that declares none of its own."
  }

  assert {
    condition = kubernetes_service.external_name["eth-blockchain"].metadata[0].labels == tomap({
      "app.kubernetes.io/component" = "cache"
    })
    error_message = "Baseline labels must apply to every namespace."
  }

  assert {
    condition     = kubernetes_service.external_name["eth-blockchain"].metadata[0].name == "listener-broker"
    error_message = "The baseline k8s_service.name must apply to every namespace that does not override it."
  }
}

run "k8s_service_per_namespace_annotations_are_namespace_scoped" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      k8s_service = {
        enabled     = true
        annotations = { "app.kubernetes.io/managed-by" = "terraform" }
        namespaces = {
          "coproc"         = { annotations = { "argocd.argoproj.io/sync-options" = "Prune=false" } }
          "eth-blockchain" = {}
        }
      }
    }
  }

  assert {
    condition = kubernetes_service.external_name["coproc"].metadata[0].annotations == tomap({
      "app.kubernetes.io/managed-by"    = "terraform"
      "argocd.argoproj.io/sync-options" = "Prune=false"
    })
    error_message = "A namespace's own annotations must be merged on top of the baseline."
  }

  assert {
    condition = kubernetes_service.external_name["eth-blockchain"].metadata[0].annotations == tomap({
      "app.kubernetes.io/managed-by" = "terraform"
    })
    error_message = "An annotation declared for one namespace must not leak into the others."
  }
}

run "k8s_service_per_namespace_values_override_the_baseline" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      k8s_service = {
        enabled     = true
        name        = "redis"
        annotations = { "argocd.argoproj.io/sync-options" = "Prune=false" }
        labels      = { "app.kubernetes.io/component" = "cache" }
        namespaces = {
          "coproc" = {}
          "gw-blockchain" = {
            name        = "redis-broker"
            annotations = { "argocd.argoproj.io/sync-options" = "Prune=true" }
            labels      = { "app.kubernetes.io/component" = "broker" }
          }
        }
      }
    }
  }

  assert {
    condition = kubernetes_service.external_name["gw-blockchain"].metadata[0].annotations == tomap({
      "argocd.argoproj.io/sync-options" = "Prune=true"
    })
    error_message = "A namespace must be able to override a baseline annotation value for itself only."
  }

  assert {
    condition = kubernetes_service.external_name["coproc"].metadata[0].annotations == tomap({
      "argocd.argoproj.io/sync-options" = "Prune=false"
    })
    error_message = "Overriding a baseline annotation in one namespace must not change the others."
  }

  assert {
    condition = kubernetes_service.external_name["gw-blockchain"].metadata[0].labels == tomap({
      "app.kubernetes.io/component" = "broker"
    })
    error_message = "A namespace must be able to override a baseline label value."
  }

  assert {
    condition     = output.k8s_service_fqdns["gw-blockchain"] == "redis-broker.gw-blockchain.svc.cluster.local"
    error_message = "A per-namespace name override must be reflected in the published FQDN."
  }

  assert {
    condition     = output.k8s_service_fqdns["coproc"] == "redis.coproc.svc.cluster.local"
    error_message = "A per-namespace name override must not change the name used in other namespaces."
  }
}

run "k8s_service_skips_disabled_namespace_entries" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      k8s_service = {
        enabled = true
        namespaces = {
          "coproc"         = {}
          "eth-blockchain" = { enabled = false }
        }
      }
    }
  }

  assert {
    condition     = toset(keys(kubernetes_service.external_name)) == toset(["coproc"])
    error_message = "A namespace entry with enabled = false must not create a Service."
  }

  assert {
    condition     = keys(output.k8s_service_fqdns) == ["coproc"]
    error_message = "k8s_service_fqdns must only list the namespaces that actually have a Service."
  }
}

run "k8s_service_targets_the_primary_endpoint" {
  command = apply

  variables {
    elasticache = {
      enabled     = true
      k8s_service = { enabled = true }
    }
  }

  assert {
    condition     = kubernetes_service.external_name["coproc"].spec[0].external_name == split(":", module.elasticache[0].replication_group_primary_endpoint_address)[0]
    error_message = "The ExternalName Service must point at the replication group primary endpoint hostname, without a port suffix."
  }
}

run "k8s_service_enabled_without_elasticache_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled     = false
      k8s_service = { enabled = true }
    }
  }

  expect_failures = [var.elasticache]
}

run "k8s_service_with_empty_namespaces_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled     = true
      k8s_service = { enabled = true, namespaces = {} }
    }
  }

  expect_failures = [var.elasticache]
}

run "k8s_service_with_every_namespace_disabled_fails_validation" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      k8s_service = {
        enabled = true
        namespaces = {
          "coproc"         = { enabled = false }
          "eth-blockchain" = { enabled = false }
        }
      }
    }
  }

  expect_failures = [var.elasticache]
}

# =============================================================================
#  RBAC / IAM authentication
# =============================================================================

run "iam_auth_disabled_by_default" {
  command = plan

  variables {
    elasticache = { enabled = true }
  }

  assert {
    condition     = length(module.user_group) == 0
    error_message = "No user group must be created when iam_auth.enabled is left at its default."
  }

  # local.iam_auth_user_group is what feeds user_group_ids on the replication
  # group; null keeps an existing cluster off RBAC entirely.
  assert {
    condition     = local.iam_auth_user_group == null
    error_message = "No user group must be attached to the replication group by default."
  }

  assert {
    condition     = length(terraform_data.iam_auth_user_group) == 0
    error_message = "The user group gate must not exist when iam_auth is disabled."
  }
}

run "iam_auth_disabled_outputs_all_null" {
  command = apply

  variables {
    elasticache = { enabled = false }
  }

  assert {
    condition     = output.iam_user_name == null
    error_message = "iam_user_name must be null when iam_auth is disabled."
  }

  assert {
    condition     = output.iam_user_arn == null
    error_message = "iam_user_arn must be null when iam_auth is disabled."
  }

  assert {
    condition     = output.iam_user_group_id == null
    error_message = "iam_user_group_id must be null when iam_auth is disabled."
  }
}

run "iam_auth_creates_an_iam_authenticated_user" {
  command = plan

  variables {
    elasticache = {
      enabled  = true
      iam_auth = { enabled = true }
    }
  }

  assert {
    condition     = length(module.user_group) == 1
    error_message = "A user group must be created when iam_auth.enabled = true."
  }

  assert {
    condition     = module.user_group[0].users["acme-mainnet-redis-iam"].authentication_mode[0].type == "iam"
    error_message = "The ElastiCache user must authenticate via IAM."
  }

  assert {
    condition = (
      module.user_group[0].users["acme-mainnet-redis-iam"].user_id ==
      module.user_group[0].users["acme-mainnet-redis-iam"].user_name
    )
    error_message = "ElastiCache requires user_id == user_name for IAM-authenticated users."
  }

  # The module's default engine is valkey: RBAC objects must still be Redis.
  assert {
    condition     = module.user_group[0].users["acme-mainnet-redis-iam"].engine == "redis"
    error_message = "RBAC users must use the Redis engine, also on Valkey replication groups."
  }

  assert {
    condition     = module.user_group[0].users["acme-mainnet-redis-iam"].passwords == null
    error_message = "An IAM-authenticated user must not carry a password."
  }

  assert {
    condition     = module.user_group[0].users["acme-mainnet-redis-iam"].access_string == "on ~* &* +@all"
    error_message = "The IAM user must default to the unrestricted access clients hold today."
  }

  assert {
    condition     = local.iam_auth_default_access == "on ~* &* +@all"
    error_message = "default_user.access must default to open so existing clients keep working."
  }
}

run "iam_auth_default_user_can_be_disabled" {
  command = plan

  variables {
    elasticache = {
      enabled  = true
      iam_auth = { enabled = true, default_user = { access = "disabled" } }
    }
  }

  assert {
    condition     = local.iam_auth_default_access == "off -@all"
    error_message = "default_user.access = disabled must turn the default user off."
  }
}

run "iam_auth_rejects_an_unknown_default_user_access" {
  command = plan

  variables {
    elasticache = {
      enabled  = true
      iam_auth = { enabled = true, default_user = { access = "on ~* +@read" } }
    }
  }

  expect_failures = [var.elasticache]
}

run "iam_auth_attaches_a_group_to_the_replication_group" {
  command = plan

  variables {
    elasticache = {
      enabled  = true
      iam_auth = { enabled = true }
    }
  }

  assert {
    condition     = local.iam_auth_user_group != null
    error_message = "A user group must be attached to the replication group when iam_auth.enabled = true."
  }

  assert {
    condition     = length(terraform_data.iam_auth_user_group) == 1
    error_message = "The group ID must reach the replication group through the terraform_data gate."
  }
}

run "iam_auth_names_are_derived_from_the_replication_group" {
  command = plan

  variables {
    elasticache = {
      enabled  = true
      iam_auth = { enabled = true }
    }
  }

  assert {
    condition     = local.iam_auth_user_group_id == "acme-mainnet-redis-users"
    error_message = "The user group ID must default to {replication_group_id}-users."
  }

  assert {
    condition     = local.iam_auth_user_name == "acme-mainnet-redis-iam"
    error_message = "The IAM user name must default to {replication_group_id}-iam."
  }

  assert {
    condition     = local.iam_auth_default_user_id == "acme-mainnet-redis-default"
    error_message = "The default user ID must default to {replication_group_id}-default."
  }
}

run "iam_auth_names_stay_distinct_within_40_chars_at_39" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      # 39 chars: the default user's cut lands right after a hyphen.
      replication_group_id = "acme-mainnet-coprocessor-valkey-primary"
      iam_auth             = { enabled = true }
    }
  }

  assert {
    condition = (
      local.iam_auth_user_group_id == "acme-mainnet-coprocessor-valkey-pr-users" &&
      local.iam_auth_user_name == "acme-mainnet-coprocessor-valkey-prim-iam" &&
      local.iam_auth_default_user_id == "acme-mainnet-coprocessor-valkey-default"
    )
    error_message = "Long IDs must be shortened before the suffix is appended, dropping any trailing hyphen."
  }

  assert {
    condition = alltrue([
      for name in [local.iam_auth_user_group_id, local.iam_auth_user_name, local.iam_auth_default_user_id] :
      length(name) <= 40 && !endswith(name, "-")
    ])
    error_message = "Derived ElastiCache names must be capped at 40 characters and must not end with a hyphen."
  }

  assert {
    condition     = length(distinct([local.iam_auth_user_group_id, local.iam_auth_user_name, local.iam_auth_default_user_id])) == 3
    error_message = "The group, IAM user and default user names must never collide."
  }
}

run "iam_auth_names_stay_distinct_within_40_chars_at_40" {
  command = plan

  variables {
    elasticache = {
      enabled              = true
      replication_group_id = "acme-mainnet-coprocessor-valkey-primary1"
      iam_auth             = { enabled = true }
    }
  }

  assert {
    condition = alltrue([
      for name in [local.iam_auth_user_group_id, local.iam_auth_user_name, local.iam_auth_default_user_id] :
      length(name) <= 40 && !endswith(name, "-")
    ])
    error_message = "Derived ElastiCache names must be capped at 40 characters and must not end with a hyphen."
  }

  assert {
    condition     = length(distinct([local.iam_auth_user_group_id, local.iam_auth_user_name, local.iam_auth_default_user_id])) == 3
    error_message = "The group, IAM user and default user names must never collide."
  }
}

run "iam_auth_names_can_be_overridden" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      iam_auth = {
        enabled       = true
        user_group_id = "custom-group"
        user_name     = "custom-user"
        access_string = "on ~coproc:* +@read +@write"
        default_user  = { user_id = "custom-default" }
      }
    }
  }

  assert {
    condition     = local.iam_auth_user_group_id == "custom-group"
    error_message = "iam_auth.user_group_id must override the derived group ID."
  }

  assert {
    condition     = local.iam_auth_default_user_id == "custom-default"
    error_message = "iam_auth.default_user.user_id must override the derived default user ID."
  }

  assert {
    condition     = module.user_group[0].users["custom-user"].access_string == "on ~coproc:* +@read +@write"
    error_message = "iam_auth.access_string must drive the IAM user ACL."
  }
}

run "iam_auth_reuses_an_existing_group" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      iam_auth = {
        enabled                = true
        existing_user_group_id = "shared-user-group"
      }
    }
  }

  # group_id / default_user_arn are try()-wrapped in the upstream submodule, so
  # they are null exactly when the group and its default user are not created.
  assert {
    condition     = module.user_group[0].group_id == null
    error_message = "No group must be created when existing_user_group_id is set."
  }

  assert {
    condition     = module.user_group[0].default_user_arn == null
    error_message = "The default user belongs to the reused group and must not be managed here."
  }

  assert {
    condition     = length(module.user_group[0].users) == 1
    error_message = "The IAM user must still be created when reusing an existing group."
  }

  assert {
    condition     = local.iam_auth_user_group == "shared-user-group"
    error_message = "The reused group must be the one attached to the replication group."
  }

  assert {
    condition     = terraform_data.iam_auth_user_group[0].input == "shared-user-group"
    error_message = "A reused group must also wait for the IAM user's association before being attached."
  }
}

run "iam_auth_requires_elasticache_enabled" {
  command = plan

  variables {
    elasticache = {
      enabled  = false
      iam_auth = { enabled = true }
    }
  }

  expect_failures = [var.elasticache]
}

run "iam_auth_requires_transit_encryption" {
  command = plan

  variables {
    elasticache = {
      enabled                    = true
      transit_encryption_enabled = false
      iam_auth                   = { enabled = true }
    }
  }

  expect_failures = [var.elasticache]
}

run "iam_auth_rejects_auth_token" {
  command = plan

  variables {
    elasticache = {
      enabled    = true
      auth_token = "some-secret-token-value"
      iam_auth   = { enabled = true }
    }
  }

  expect_failures = [var.elasticache]
}

run "iam_auth_rejects_an_engine_version_below_7_2" {
  command = plan

  variables {
    elasticache = {
      enabled        = true
      engine         = "valkey"
      engine_version = "7.0"
      iam_auth       = { enabled = true }
    }
  }

  expect_failures = [var.elasticache]
}

run "iam_auth_rejects_both_group_ids" {
  command = plan

  variables {
    elasticache = {
      enabled = true
      iam_auth = {
        enabled                = true
        existing_user_group_id = "shared-user-group"
        user_group_id          = "custom-group"
      }
    }
  }

  expect_failures = [var.elasticache]
}
