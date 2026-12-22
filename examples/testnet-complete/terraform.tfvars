# ==============================================================================
# PLEASE NOTE the variables provided below, in conjunction with module defaults,
# make for a complete deployment.
#
# For additional info on available parameters, see root module variables.tf for
# full variable schema.
# ==============================================================================

# =============================================================================
#  Core
# =============================================================================
partner_name = "acme" # CHANGE ME: lowercase, used as a prefix in resource names
environment  = "testnet"
aws_region   = "eu-west-1" # CHANGE ME: AWS region to deploy into

default_tags = {
  Partner     = "acme" # CHANGE ME: match partner_name
  Environment = "testnet"
  ManagedBy   = "terraform"
}

# =============================================================================
#  Networking
# =============================================================================
networking = {
  enabled = true

  vpc = {
    cidr               = "10.1.0.0/16"                              # CHANGE ME: must not overlap with existing VPCs
    availability_zones = ["eu-west-1a", "eu-west-1b", "eu-west-1c"] # CHANGE ME: match aws_region
    single_nat_gateway = true
  }
}

# =============================================================================
#  EKS
# =============================================================================
eks = {
  enabled = true

  cluster = {
    # Private-only by default — restrict endpoint_public_access_cidrs to your office / VPN IP range.
    endpoint_public_access       = true
    endpoint_public_access_cidrs = ["x.x.x.x/32"] # CHANGE ME: restrict to known IPs
  }

  node_groups = {
    groups = {
      default = {
        instance_types = ["m6i.large"]
      }
    }
  }

  karpenter = {
    enabled          = true
    rule_name_prefix = "coproc"

    controller_nodegroup = {
      enabled        = true
      instance_types = ["t3.small"]
    }
  }
}

# =============================================================================
#  RDS (PostgreSQL)
# =============================================================================
rds = {
  enabled  = true
  db_name  = "coprocessor"
  username = "coprocessor"
}

# =============================================================================
#  S3
# =============================================================================
s3 = {
  buckets = {
    coprocessor = {
      preconfigured_bucket_access_profile = "public"

      cloudfront = {
        enabled             = true
        acm_certificate_arn = ""   # CHANGE ME: ACM cert ARN (must be in us-east-1)
        aliases             = [""] # CHANGE ME: your CloudFront custom hostname(s)
      }
    }
  }
}

# =============================================================================
#  k8s Coprocessor Dependencies
# =============================================================================
k8s_coprocessor_deps = {
  enabled = true

  namespaces = {
    coproc             = { enabled = true }
    coproc-admin       = { enabled = true }
    monitoring         = { enabled = true }
    gw-blockchain      = { enabled = true }
    eth-blockchain     = { enabled = true }
    polygon-blockchain = { enabled = true }
    bnb-blockchain     = { enabled = true }
    karpenter          = { enabled = true }
  }

  service_accounts = {
    coprocessor = { enabled = true }
    sns_worker  = { enabled = true }
    db_admin    = { enabled = true }
    tx_sender   = { enabled = true }
    s3_migrate  = { enabled = true }
  }

  storage_classes = {
    gp3 = { enabled = true }
  }

  security_group_policies = {
    rds_client = { enabled = true }
    listener_rds_client = {
      enabled    = false
      namespaces = ["eth-blockchain", "polygon-blockchain", "bnb-blockchain", "coproc-admin"]
    }
  }

  external_name_services = {
    listener-database    = { enabled = false, namespace = "coproc" }
    coprocessor-database = { enabled = true }
  }
}

# =============================================================================
#  k8s System Charts
# =============================================================================
k8s_system_charts = {
  enabled = true # CHANGE ME: refer to operator documentation regarding order of deployments

  defaults = {
    karpenter_nodepools = {
      enabled = true # CHANGE ME: refer to operator documentation regarding order of deployments
      gpu = {
        enabled          = false
        node_count       = 1
        capacity_type    = "on-demand"
        sharing_strategy = "mig"
        sharing_replicas = 3
      }
    }
    prometheus_operator_crds     = { enabled = true }
    metrics_server               = { enabled = true }
    karpenter                    = { enabled = true }
    prometheus_rds_exporter      = { enabled = true }
    prometheus_postgres_exporter = { enabled = true }
    coprocessor_sql_exporter     = { enabled = true }

    k8s_monitoring = {
      enabled = true

      prometheus_url = "" # CHANGE ME
      loki_url       = "" # CHANGE ME
      otlp_url       = "" # CHANGE ME
    }
  }
}

# =============================================================================
#  KMS
# =============================================================================
kms = {
  enabled = true
}

# =============================================================================
#  Listener v2
# =============================================================================
# Listener v2 draft: opt in to all four entries together (including
# listener_rds_client and listener-database above). Requires pod SG support.
listener_rds = {
  enabled                      = false
  db_name                      = "listener"
  allow_private_subnet_ingress = false
  multi_az                     = false
  backup_retention_period      = 30
  parameters                   = [{ name = "rds.force_ssl", value = "1" }]
}

# New cache only. Supply listener_broker_token via a protected input, not here.
# Requires approval for token storage in encrypted Terraform state.
elasticache = {
  enabled                    = false
  engine                     = "valkey"
  engine_version             = "7.2"
  node_type                  = "cache.r7g.large"
  data_tiering_enabled       = false
  num_cache_clusters         = 3
  multi_az_enabled           = true
  automatic_failover_enabled = true
  at_rest_encryption_enabled = true
  transit_encryption_enabled = true
  snapshot_retention_limit   = 7
}
