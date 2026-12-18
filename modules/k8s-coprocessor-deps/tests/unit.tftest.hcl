mock_provider "aws" {
  # aws_iam_policy_document.json is used as assume_role_policy on IAM roles.
  # The AWS provider validates JSON at plan time, so the mock must return
  # a valid (empty) policy document.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

# kubernetes_manifest requires a live cluster client at plan time to validate
# the manifest against the cluster's OpenAPI. mock_provider intercepts that
# call so SecurityGroupPolicy resources can be planned without a real cluster.
mock_provider "kubernetes" {}


# Shared defaults across all runs.
# rds_client_security_group_id is supplied by default so the rds_client SGP
# precondition (security_group_ids must be non-null) doesn't fire in tests
# that don't explicitly exercise it.
variables {
  partner_name                 = "acme"
  environment                  = "testnet"
  oidc_provider_arn            = "arn:aws:iam::123456789012:oidc-provider/oidc.eks.eu-west-1.amazonaws.com/id/EXAMPLE1234567890"
  rds_client_security_group_id = "sg-0123456789abcdef0"
  rds_instance_resource_id     = "db-ABCDEFGHIJKLMNOP"
  rds_instance_hostname        = "mydb.abc.eu-west-1.rds.amazonaws.com"
  kms_key_arn                  = "arn:aws:kms:eu-west-1:123456789012:key/11111111-2222-3333-4444-555555555555"
}

# =============================================================================
#  enabled = false
# =============================================================================

run "disabled_creates_no_resources" {
  command = plan

  variables {
    k8s = { enabled = false }
  }

  assert {
    condition     = length(kubernetes_namespace.this) == 0
    error_message = "No namespaces must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(kubernetes_service_account.this) == 0
    error_message = "No service accounts must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(aws_iam_policy.service_account) == 0
    error_message = "No IAM policies must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(aws_iam_role.service_account) == 0
    error_message = "No IAM roles must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 0
    error_message = "No ExternalName services must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(kubernetes_storage_class_v1.this) == 0
    error_message = "No storage classes must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(kubernetes_config_map.db_admin_config) == 0
    error_message = "No db-admin configmap must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(kubernetes_config_map.coprocessor_config) == 0
    error_message = "No coprocessor configmap must be created when k8s.enabled = false."
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 0
    error_message = "No SecurityGroupPolicy resources must be created when k8s.enabled = false."
  }
}

# =============================================================================
#  Namespaces
# =============================================================================

run "one_namespace_resource_per_map_entry" {
  command = plan

  variables {
    k8s = {
      enabled = true
      namespaces = {
        coprocessor         = {}
        coprocessor-workers = {}
      }
    }
  }

  assert {
    condition     = length(kubernetes_namespace.this) == 2
    error_message = "One kubernetes_namespace must be created per namespaces map entry."
  }
}

run "namespace_name_matches_map_key" {
  command = plan

  variables {
    k8s = {
      enabled = true
      namespaces = {
        coprocessor = {}
      }
    }
  }

  assert {
    condition     = kubernetes_namespace.this["coprocessor"].metadata[0].name == "coprocessor"
    error_message = "Namespace name must match the map key."
  }
}

run "namespace_labels_and_annotations_are_merged" {
  command = plan

  variables {
    k8s = {
      enabled = true
      namespaces = {
        coprocessor = {
          labels      = { "team" = "platform" }
          annotations = { "owner" = "infra" }
        }
      }
    }
  }

  assert {
    condition     = kubernetes_namespace.this["coprocessor"].metadata[0].labels["team"] == "platform"
    error_message = "User-supplied namespace labels must be present."
  }

  assert {
    condition     = kubernetes_namespace.this["coprocessor"].metadata[0].annotations["owner"] == "infra"
    error_message = "User-supplied namespace annotations must be present."
  }
}

# =============================================================================
#  Service accounts + IAM
# =============================================================================

run "one_set_of_iam_resources_per_service_account" {
  command = plan

  variables {
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
        extra = {
          custom-sns = {
            name = "custom-sns"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["sns:Publish"]
                resources = ["arn:aws:sns:eu-west-1:123456789012:my-topic"]
              }
            ]
          }
          coprocessor = {
            name = "coprocessor"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["s3:GetObject"]
                resources = ["arn:aws:s3:::my-bucket/*"]
              }
            ]
          }
        }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
    }
  }

  assert {
    condition     = length(kubernetes_service_account.this) == 2
    error_message = "One kubernetes_service_account must be created per service_accounts entry."
  }

  assert {
    condition     = length(aws_iam_policy.service_account) == 2
    error_message = "One IAM policy must be created per service_accounts entry."
  }

  assert {
    condition     = length(aws_iam_role.service_account) == 2
    error_message = "One IAM role must be created per service_accounts entry."
  }

  assert {
    condition     = length(aws_iam_role_policy_attachment.service_account) == 2
    error_message = "One IAM role policy attachment must be created per service_accounts entry."
  }
}

run "iam_role_name_defaults_to_key_partner_env" {
  command = plan

  variables {
    k8s = {
      enabled = true
      service_accounts = {
        extra = {
          sns-worker = {
            name = "sns-worker"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["sns:Publish"]
                resources = ["arn:aws:sns:eu-west-1:123456789012:my-topic"]
              }
            ]
          }
        }
      }
    }
  }

  assert {
    condition     = aws_iam_role.service_account["sns-worker"].name == "sns-worker-acme-testnet"
    error_message = "IAM role name must default to '<key>-<partner_name>-<environment>'."
  }

  assert {
    condition     = aws_iam_policy.service_account["sns-worker"].name == "sns-worker-acme-testnet"
    error_message = "IAM policy name must default to '<key>-<partner_name>-<environment>'."
  }
}

run "iam_role_name_override_is_respected" {
  command = plan

  variables {
    k8s = {
      enabled = true
      service_accounts = {
        extra = {
          event-publisher = {
            name                   = "event-publisher"
            iam_role_name_override = "my-custom-role-name"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["sns:Publish"]
                resources = ["arn:aws:sns:eu-west-1:123456789012:my-topic"]
              }
            ]
          }
        }
      }
    }
  }

  assert {
    condition     = aws_iam_role.service_account["event-publisher"].name == "my-custom-role-name"
    error_message = "iam_role_name_override must replace the computed role name."
  }
}

# =============================================================================
#  default_namespace fallback
# =============================================================================

run "sa_without_namespace_uses_default_namespace" {
  command = plan

  variables {
    k8s = {
      enabled           = true
      default_namespace = "coprocessor"
      service_accounts = {
        extra = {
          sns-worker = {
            name = "sns-worker"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["sns:Publish"]
                resources = ["arn:aws:sns:eu-west-1:123456789012:my-topic"]
              }
            ]
          }
        }
      }
    }
  }

  assert {
    condition     = kubernetes_service_account.this["sns-worker"].metadata[0].namespace == "coprocessor"
    error_message = "Service account without explicit namespace must use k8s.default_namespace."
  }
}

run "sa_with_namespace_override_uses_its_own_namespace" {
  command = plan

  variables {
    k8s = {
      enabled           = true
      default_namespace = "coprocessor"
      service_accounts = {
        extra = {
          sns-worker = {
            name      = "sns-worker"
            namespace = "coprocessor-workers"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["sns:Publish"]
                resources = ["arn:aws:sns:eu-west-1:123456789012:my-topic"]
              }
            ]
          }
        }
      }
    }
  }

  assert {
    condition     = kubernetes_service_account.this["sns-worker"].metadata[0].namespace == "coprocessor-workers"
    error_message = "Service account with explicit namespace must use its own namespace, not default_namespace."
  }
}

# =============================================================================
#  ExternalName services
# =============================================================================

run "one_external_name_service_per_map_entry" {
  command = plan

  variables {
    k8s = {
      enabled = true
      external_name_services = {
        coprocessor-db    = { endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432" }
        coprocessor-redis = { endpoint = "mycluster.abc123.euw1.cache.amazonaws.com:6379" }
      }
    }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 2
    error_message = "One ExternalName service must be created per external_name_services entry."
  }
}

run "external_name_service_strips_port_from_endpoint" {
  command = plan

  variables {
    k8s = {
      enabled = true
      external_name_services = {
        coprocessor-db = { endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432" }
      }
    }
  }

  assert {
    condition     = kubernetes_service.external_name["coprocessor-db"].spec[0].external_name == "mydb.abc123.eu-west-1.rds.amazonaws.com"
    error_message = "ExternalName service must strip the port from the endpoint."
  }
}

run "external_name_service_uses_default_namespace" {
  command = plan

  variables {
    k8s = {
      enabled           = true
      default_namespace = "coprocessor"
      external_name_services = {
        coprocessor-db = { endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432" }
      }
    }
  }

  assert {
    condition     = kubernetes_service.external_name["coprocessor-db"].metadata[0].namespace == "coprocessor"
    error_message = "ExternalName service without explicit namespace must use k8s.default_namespace."
  }
}

run "external_name_service_namespace_override_is_respected" {
  command = plan

  variables {
    k8s = {
      enabled           = true
      default_namespace = "coprocessor"
      external_name_services = {
        coprocessor-db = {
          endpoint  = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432"
          namespace = "data-plane"
        }
      }
    }
  }

  assert {
    condition     = kubernetes_service.external_name["coprocessor-db"].metadata[0].namespace == "data-plane"
    error_message = "ExternalName service with explicit namespace must use its own namespace, not default_namespace."
  }
}

run "external_name_service_name_defaults_to_map_key" {
  command = plan

  variables {
    k8s = {
      enabled = true
      external_name_services = {
        coprocessor-db = { endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432" }
      }
    }
  }

  assert {
    condition     = kubernetes_service.external_name["coprocessor-db"].metadata[0].name == "coprocessor-db"
    error_message = "ExternalName service without an explicit name must fall back to the map key."
  }
}

run "external_name_service_name_override_is_respected" {
  command = plan

  variables {
    k8s = {
      enabled = true
      external_name_services = {
        listener-db-eth = {
          name     = "listener-database"
          endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432"
        }
      }
    }
  }

  assert {
    condition     = kubernetes_service.external_name["listener-db-eth"].metadata[0].name == "listener-database"
    error_message = "ExternalName service with an explicit name must use it instead of the map key."
  }
}

run "external_name_service_same_name_in_two_namespaces" {
  command = plan

  variables {
    k8s = {
      enabled = true
      external_name_services = {
        listener-db-eth = {
          name      = "listener-database"
          namespace = "eth-blockchain"
          endpoint  = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432"
        }
        listener-db-coproc = {
          name      = "listener-database"
          namespace = "coproc"
          endpoint  = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432"
        }
      }
    }
  }

  assert {
    condition = alltrue([
      kubernetes_service.external_name["listener-db-eth"].metadata[0].name == "listener-database",
      kubernetes_service.external_name["listener-db-coproc"].metadata[0].name == "listener-database",
    ])
    error_message = "The same Service name must be publishable from two entries."
  }

  assert {
    condition = alltrue([
      kubernetes_service.external_name["listener-db-eth"].metadata[0].namespace == "eth-blockchain",
      kubernetes_service.external_name["listener-db-coproc"].metadata[0].namespace == "coproc",
    ])
    error_message = "Each entry sharing a Service name must land in its own namespace."
  }
}

run "renamed_listener_entry_still_reaches_coprocessor_config" {
  command = plan

  variables {
    s3_bucket_names = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled = true
      namespaces = {
        coproc         = {}
        eth-blockchain = {}
      }
      # Keyed by namespace, named "listener-database" — the ConfigMap must still
      # find it, because the lookup is on the Service name, not the map key.
      external_name_services = {
        listener-db-eth = {
          name      = "listener-database"
          namespace = "eth-blockchain"
          endpoint  = "listenerdb.abc.eu-west-1.rds.amazonaws.com:5432"
        }
      }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = { gp3 = { enabled = false } }
    }
  }

  assert {
    condition = alltrue([
      for cm in values(kubernetes_config_map.coprocessor_config) :
      cm.data.LISTENER_DATABASE_ENDPOINT == "listener-database.eth-blockchain.svc.cluster.local"
    ])
    error_message = "LISTENER_DATABASE_ENDPOINT must resolve from the Service name even when the map key differs."
  }
}

run "external_name_service_rejects_duplicate_name_in_one_namespace" {
  command = plan

  variables {
    k8s = {
      enabled           = true
      default_namespace = "coproc"
      external_name_services = {
        listener-db = {
          name     = "listener-database"
          endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432"
        }
        listener-db-alias = {
          name     = "listener-database"
          endpoint = "mydb.abc123.eu-west-1.rds.amazonaws.com:5432"
        }
      }
    }
  }

  expect_failures = [
    var.k8s,
  ]
}

# =============================================================================
#  Storage classes
# =============================================================================

run "one_storage_class_per_map_entry" {
  command = plan

  variables {
    k8s = {
      enabled = true
      storage_classes = {
        extra = {
          gp3  = { provisioner = "ebs.csi.aws.com" }
          gp3i = { provisioner = "ebs.csi.aws.com", parameters = { type = "gp3", iops = "16000" } }
        }
      }
    }
  }

  assert {
    condition     = length(kubernetes_storage_class_v1.this) == 2
    error_message = "One storage class must be created per storage_classes.extra map entry."
  }
}

run "storage_class_name_matches_map_key" {
  command = plan

  variables {
    k8s = {
      enabled = true
      storage_classes = {
        gp3 = { enabled = false }
        extra = {
          gp3 = { provisioner = "ebs.csi.aws.com" }
        }
      }
    }
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].metadata[0].name == "gp3"
    error_message = "Storage class name must match the map key."
  }
}

run "storage_class_provisioner_and_parameters_are_set" {
  command = plan

  variables {
    k8s = {
      enabled = true
      storage_classes = {
        gp3 = { enabled = false }
        extra = {
          gp3 = {
            provisioner = "ebs.csi.aws.com"
            parameters  = { type = "gp3", encrypted = "true", fsType = "ext4" }
          }
        }
      }
    }
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].storage_provisioner == "ebs.csi.aws.com"
    error_message = "Storage class provisioner must match the configured value."
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].parameters["type"] == "gp3"
    error_message = "Storage class parameters must be passed through."
  }
}

run "storage_class_default_annotation_is_applied" {
  command = plan

  variables {
    k8s = {
      enabled = true
      storage_classes = {
        gp3 = { enabled = false }
        extra = {
          gp3 = {
            provisioner = "ebs.csi.aws.com"
            annotations = { "storageclass.kubernetes.io/is-default-class" = "true" }
          }
        }
      }
    }
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].metadata[0].annotations["storageclass.kubernetes.io/is-default-class"] == "true"
    error_message = "Storage class default annotation must be applied."
  }
}

# =============================================================================
#  Built-in defaults
# =============================================================================

run "defaults_all_disabled_creates_no_builtin_resources" {
  command = plan

  variables {
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
    }
  }

  assert {
    condition     = length(kubernetes_service_account.this) == 0
    error_message = "No service accounts must be created when all defaults are disabled."
  }

  assert {
    condition     = length(kubernetes_storage_class_v1.this) == 0
    error_message = "No storage classes must be created when all defaults are disabled."
  }
}

run "defaults_sns_worker_sa_is_created" {
  command = plan

  variables {
    s3_bucket_arns = { coprocessor = "arn:aws:s3:::acme-testnet-coprocessor" }
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = true }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
      namespaces = { coproc = {} }
    }
  }

  assert {
    condition     = contains(keys(kubernetes_service_account.this), "sns-worker")
    error_message = "Built-in sns-worker service account must be created."
  }

  assert {
    condition     = kubernetes_service_account.this["sns-worker"].metadata[0].name == "sns-worker"
    error_message = "Built-in sns-worker service account name must be 'sns-worker'."
  }

  assert {
    condition     = kubernetes_service_account.this["sns-worker"].metadata[0].namespace == "coproc"
    error_message = "Built-in sns-worker service account must use default_namespace."
  }

  assert {
    condition     = contains(keys(aws_iam_role.service_account), "sns-worker")
    error_message = "Built-in sns-worker must create an IRSA role."
  }
}

run "defaults_db_admin_sa_is_created" {
  command = plan

  variables {
    rds_master_secret_arn = "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-test"
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = true }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
      namespaces = { coproc-admin = {} }
    }
  }

  assert {
    condition     = contains(keys(kubernetes_service_account.this), "db-admin")
    error_message = "Built-in db-admin service account must be created."
  }

  assert {
    condition     = kubernetes_service_account.this["db-admin"].metadata[0].namespace == "coproc-admin"
    error_message = "Built-in db-admin service account must use the coproc-admin namespace."
  }

  assert {
    condition     = contains(keys(aws_iam_role.service_account), "db-admin")
    error_message = "Built-in db-admin must create an IRSA role."
  }
}

run "defaults_gp3_storage_class_is_created" {
  command = plan

  variables {
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = true }
      }
    }
  }

  assert {
    condition     = contains(keys(kubernetes_storage_class_v1.this), "gp3")
    error_message = "Built-in gp3 storage class must be created."
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].storage_provisioner == "ebs.csi.aws.com"
    error_message = "Built-in gp3 storage class must use the EBS CSI provisioner."
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].parameters["encrypted"] == "true"
    error_message = "Built-in gp3 storage class must have encrypted = true."
  }

  assert {
    condition     = kubernetes_storage_class_v1.this["gp3"].metadata[0].annotations["storageclass.kubernetes.io/is-default-class"] == "true"
    error_message = "Built-in gp3 storage class must be marked as the cluster default."
  }
}

run "defaults_sns_worker_s3_bucket_key_override_is_respected" {
  command = plan

  variables {
    s3_bucket_arns = { my-custom-bucket = "arn:aws:s3:::acme-testnet-custom" }
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = true, s3_bucket_key = "my-custom-bucket" }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
      namespaces = { coproc = {} }
    }
  }

  assert {
    condition     = contains(keys(kubernetes_service_account.this), "sns-worker")
    error_message = "sns-worker service account must still be created with a custom s3_bucket_key."
  }
}

run "defaults_tx_sender_sa_is_created_with_kms_access" {
  command = plan

  variables {
    kms_key_arn = "arn:aws:kms:eu-west-1:123456789012:key/abcd1234-ef56-7890-abcd-ef1234567890"
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = true }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
      namespaces = { gw-blockchain = {} }
    }
  }

  assert {
    condition     = contains(keys(kubernetes_service_account.this), "tx-sender")
    error_message = "Built-in tx-sender service account must be created."
  }

  assert {
    condition     = kubernetes_service_account.this["tx-sender"].metadata[0].name == "tx-sender"
    error_message = "Built-in tx-sender service account name must be 'tx-sender'."
  }

  assert {
    condition     = kubernetes_service_account.this["tx-sender"].metadata[0].namespace == "gw-blockchain"
    error_message = "Built-in tx-sender service account must be in the gw-blockchain namespace."
  }

  assert {
    condition     = aws_iam_role.service_account["tx-sender"].name == "tx-sender-acme-testnet"
    error_message = "tx-sender IAM role must follow '<key>-<partner_name>-<environment>' pattern."
  }
}

run "s3_migrate_sa_is_not_created_by_default" {
  command = plan

  variables {
    s3_bucket_arns = { coprocessor = "arn:aws:s3:::acme-testnet-coprocessor" }
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
      namespaces = { coproc = {} }
    }
  }

  assert {
    condition     = !contains(keys(kubernetes_service_account.this), "s3-migrate")
    error_message = "s3-migrate must not be created unless explicitly enabled — it grants read on a bucket outside the partner account."
  }
}

run "s3_migrate_sa_is_created_with_source_and_destination_access" {
  command = plan

  variables {
    s3_bucket_arns = { coprocessor = "arn:aws:s3:::acme-testnet-coprocessor" }
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
        s3_migrate = { enabled = true }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
      namespaces = { coproc-admin = {} }
    }
  }

  assert {
    condition     = kubernetes_service_account.this["s3-migrate"].metadata[0].name == "s3-migrate"
    error_message = "Built-in s3-migrate service account name must be 's3-migrate'."
  }

  assert {
    condition     = kubernetes_service_account.this["s3-migrate"].metadata[0].namespace == "coproc-admin"
    error_message = "Built-in s3-migrate service account must be in the coproc-admin namespace."
  }

  assert {
    condition     = aws_iam_role.service_account["s3-migrate"].name == "s3-migrate-acme-testnet"
    error_message = "s3-migrate IAM role must follow '<key>-<partner_name>-<environment>' pattern."
  }

  # Two statements: the wildcard source read from iam_policy_statements, plus
  # the destination-bucket write auto-generated from s3_bucket_access. The
  # rendered JSON itself cannot be asserted here because mock_data stubs it out.
  assert {
    condition     = length(data.aws_iam_policy_document.service_account["s3-migrate"].statement) == 2
    error_message = "s3-migrate policy must hold exactly two statements: source read and destination write."
  }

  assert {
    condition     = data.aws_iam_policy_document.service_account["s3-migrate"].statement[0].resources == toset(["*"])
    error_message = "s3-migrate source read must be granted on the '*' wildcard."
  }

  assert {
    condition = contains(
      data.aws_iam_policy_document.service_account["s3-migrate"].statement[1].actions,
      "s3:PutObject"
    )
    error_message = "s3-migrate must be granted PutObject on the destination bucket."
  }
}

run "db_admin_config_configmap_is_created" {
  command = plan

  variables {
    rds_master_secret_arn = "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-test"
    s3_bucket_names       = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled    = true
      namespaces = { coproc-admin = {} }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = true }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
    }
  }

  assert {
    condition     = length(kubernetes_config_map.db_admin_config) == 1
    error_message = "db-admin configmap must be created when k8s.enabled = true."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].metadata[0].name == "db-admin-config"
    error_message = "Configmap name must be 'db-admin-config'."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].metadata[0].namespace == "coproc-admin"
    error_message = "Configmap must be created in the coproc-admin namespace."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].data["RDS_ADMIN_SECRET_ID"] == "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-test"
    error_message = "Configmap data.RDS_ADMIN_SECRET_ID must equal the supplied rds_master_secret_arn."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].data["S3_BUCKET_NAME"] == "acme-testnet-coprocessor-abc123"
    error_message = "Configmap data.S3_BUCKET_NAME must resolve the s3_migrate destination bucket."
  }
}

run "coprocessor_config_configmap_is_created_per_target_namespace" {
  command = plan

  variables {
    s3_bucket_names = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled = true
      namespaces = {
        coproc         = {}
        eth-blockchain = {}
        gw-blockchain  = {}
      }
      external_name_services = {
        coprocessor-database = { endpoint = "mydb.abc.eu-west-1.rds.amazonaws.com:5432" }
      }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
    }
  }

  assert {
    condition     = toset(keys(kubernetes_config_map.coprocessor_config)) == toset(["coproc", "eth-blockchain", "gw-blockchain", "polygon-blockchain", "bnb-blockchain"])
    error_message = "One coprocessor-config configmap must be created per target namespace."
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["S3_BUCKET_NAME"] == "acme-testnet-coprocessor-abc123"
    error_message = "S3_BUCKET_NAME must equal the supplied bucket name for the configured s3_bucket_key."
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["DATABASE_ENDPOINT"] == "coprocessor-database.coproc.svc.cluster.local"
    error_message = "DATABASE_ENDPOINT must be the in-cluster DNS name of the coprocessor-database ExternalName service."
  }
}

run "extra_service_account_overrides_builtin_with_same_key" {
  command = plan

  variables {
    k8s = {
      enabled = true
      service_accounts = {
        sns_worker = { enabled = true }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
        extra = {
          sns-worker = {
            name = "sns-worker"
            iam_policy_statements = [
              {
                effect    = "Allow"
                actions   = ["s3:GetObject"]
                resources = ["arn:aws:s3:::override-bucket/*"]
              }
            ]
          }
        }
      }
      storage_classes = {
        gp3 = { enabled = false }
      }
    }
  }

  assert {
    condition     = length(kubernetes_service_account.this) == 1
    error_message = "Extra entry must override the built-in — no duplicate service account."
  }

  assert {
    condition     = contains(keys(kubernetes_service_account.this), "sns-worker")
    error_message = "The sns-worker service account must still exist after the override."
  }
}

# =============================================================================
#  SecurityGroupPolicy (EKS Security Groups for Pods)
# =============================================================================

run "rds_client_policy_precondition_fires_when_sg_id_is_null" {
  command = plan

  variables {
    rds_client_security_group_id = null

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client = { enabled = true }
      }
    }
  }

  expect_failures = [
    resource.kubernetes_manifest.security_group_policy,
  ]
}

run "rds_client_policy_skipped_when_disabled" {
  command = plan

  variables {
    rds_client_security_group_id = "sg-0123456789abcdef0"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client = { enabled = false }
      }
    }
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 0
    error_message = "No SecurityGroupPolicy must be created when rds_client.enabled = false."
  }
}

run "rds_client_policy_creates_one_per_namespace" {
  command = plan

  variables {
    rds_client_security_group_id = "sg-0123456789abcdef0"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client = {
          enabled    = true
          namespaces = ["coproc-admin", "coproc", "gw-blockchain", "eth-blockchain", "monitoring"]
        }
      }
    }
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 5
    error_message = "One SecurityGroupPolicy must be created per namespace in the rds_client.namespaces list."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["rds-client-monitoring"].manifest.metadata.name == "rds-client"
    error_message = "SecurityGroupPolicy name must be 'rds-client'."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["rds-client-monitoring"].manifest.metadata.namespace == "monitoring"
    error_message = "SecurityGroupPolicy namespace must match the namespace in the rds_client.namespaces list."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["rds-client-monitoring"].manifest.spec.podSelector.matchLabels["network/rds-client"] == "true"
    error_message = "SecurityGroupPolicy default podSelector must match label 'network/rds-client = true'."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["rds-client-monitoring"].manifest.spec.securityGroups.groupIds[0] == "sg-0123456789abcdef0"
    error_message = "SecurityGroupPolicy securityGroups.groupIds must contain the rds_client_security_group_id."
  }
}

run "rds_client_policy_label_overrides_are_respected" {
  command = plan

  variables {
    rds_client_security_group_id = "sg-0123456789abcdef0"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client = {
          enabled         = true
          namespaces      = ["coproc"]
          pod_label_key   = "custom.io/rds-client"
          pod_label_value = "yes"
        }
      }
    }
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["rds-client-coproc"].manifest.spec.podSelector.matchLabels["custom.io/rds-client"] == "yes"
    error_message = "SecurityGroupPolicy podSelector must reflect the configured pod_label_key and pod_label_value."
  }
}

run "extra_security_group_policies_are_created" {
  command = plan

  variables {
    rds_client_security_group_id = "sg-0123456789abcdef0"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client = { enabled = false }
        extra = {
          redis-client = {
            namespace          = "coproc"
            pod_selector       = { "network/redis-client" = "true" }
            security_group_ids = ["sg-aaaa1111", "sg-bbbb2222"]
          }
        }
      }
    }
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 1
    error_message = "Extra SecurityGroupPolicy must be created."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["redis-client"].manifest.metadata.name == "redis-client"
    error_message = "Extra SecurityGroupPolicy name must match the map key."
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy["redis-client"].manifest.spec.securityGroups.groupIds) == 2
    error_message = "Extra SecurityGroupPolicy securityGroups.groupIds must contain all configured SG IDs."
  }
}

# =============================================================================
#  Listener RDS
#
#  A dedicated listener RDS instance is surfaced alongside the coprocessor one:
#  its master secret is granted to any SA with rds_master_secret_access, and its
#  endpoint is published as a second key on the coprocessor-config ConfigMap.
#  Both are additive — the existing RDS_ADMIN_SECRET_ID and DATABASE_ENDPOINT
#  keys keep their names and values because GitOps charts consume them.
# =============================================================================

run "listener_secret_arn_appears_in_db_admin_configmap" {
  command = plan

  variables {
    rds_master_secret_arn          = "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-coproc"
    listener_rds_master_secret_arn = "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-listener"
    s3_bucket_names                = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled    = true
      namespaces = { coproc-admin = {} }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = true }
        tx_sender  = { enabled = false }
      }
      storage_classes = { gp3 = { enabled = false } }
    }
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].data["RDS_ADMIN_SECRET_ID"] == "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-coproc"
    error_message = "RDS_ADMIN_SECRET_ID must keep its existing name and value; GitOps charts consume it."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].data["LISTENER_RDS_ADMIN_SECRET_ID"] == "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-listener"
    error_message = "LISTENER_RDS_ADMIN_SECRET_ID must equal the supplied listener_rds_master_secret_arn."
  }

  assert {
    condition     = length(local.rds_master_secret_arns) == 2
    error_message = "Both master secret ARNs must be granted when the listener RDS is enabled."
  }
}

run "listener_secret_absent_when_not_supplied" {
  command = plan

  variables {
    rds_master_secret_arn = "arn:aws:secretsmanager:eu-west-1:123456789012:secret:rds!db-coproc"
    s3_bucket_names       = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled    = true
      namespaces = { coproc-admin = {} }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = true }
        tx_sender  = { enabled = false }
      }
      storage_classes = { gp3 = { enabled = false } }
    }
  }

  assert {
    condition     = length(local.rds_master_secret_arns) == 1
    error_message = "Only the coprocessor secret must be granted when no listener ARN is supplied."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].data["LISTENER_RDS_ADMIN_SECRET_ID"] == null
    error_message = "LISTENER_RDS_ADMIN_SECRET_ID must be null when no listener RDS is configured."
  }
}

run "no_secret_arns_grants_nothing" {
  command = plan

  variables {
    k8s = {
      enabled    = true
      namespaces = { coproc-admin = {} }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = true }
        tx_sender  = { enabled = false }
      }
      storage_classes = { gp3 = { enabled = false } }
    }
  }

  assert {
    condition     = length(local.rds_master_secret_arns) == 0
    error_message = "No secret ARNs must be collected when neither RDS instance supplies one."
  }
}

run "listener_database_endpoint_published_to_coprocessor_config" {
  command = plan

  variables {
    s3_bucket_names = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled = true
      namespaces = {
        coproc         = {}
        eth-blockchain = {}
        gw-blockchain  = {}
      }
      external_name_services = {
        coprocessor-database = { endpoint = "coprocdb.abc.eu-west-1.rds.amazonaws.com:5432" }
        listener-database    = { endpoint = "listenerdb.abc.eu-west-1.rds.amazonaws.com:5432" }
      }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = { gp3 = { enabled = false } }
    }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 2
    error_message = "Both the coprocessor-database and listener-database ExternalName services must be created."
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["DATABASE_ENDPOINT"] == "coprocessor-database.coproc.svc.cluster.local"
    error_message = "DATABASE_ENDPOINT must be unchanged by the addition of the listener DB."
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["LISTENER_DATABASE_ENDPOINT"] == "listener-database.coproc.svc.cluster.local"
    error_message = "LISTENER_DATABASE_ENDPOINT must be the in-cluster DNS name of the listener-database ExternalName service."
  }
}

run "listener_database_endpoint_null_without_listener_service" {
  command = plan

  variables {
    s3_bucket_names = { coprocessor = "acme-testnet-coprocessor-abc123" }
    k8s = {
      enabled    = true
      namespaces = { coproc = {} }
      external_name_services = {
        coprocessor-database = { endpoint = "coprocdb.abc.eu-west-1.rds.amazonaws.com:5432" }
      }
      service_accounts = {
        sns_worker = { enabled = false }
        db_admin   = { enabled = false }
        tx_sender  = { enabled = false }
      }
      storage_classes = { gp3 = { enabled = false } }
    }
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["LISTENER_DATABASE_ENDPOINT"] == null
    error_message = "LISTENER_DATABASE_ENDPOINT must be null when no listener-database service is configured."
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["DATABASE_ENDPOINT"] == "coprocessor-database.coproc.svc.cluster.local"
    error_message = "DATABASE_ENDPOINT must still resolve when only the coprocessor DB is configured."
  }
}

# =============================================================================
#  Listener RDS SecurityGroupPolicy
#
#  The listener database gets its own client SG under its own pod label, so a
#  pod reaches only the database whose label it carries. A pod that needs both
#  (db-admin, exporters scraping both) must carry both labels.
# =============================================================================

run "listener_rds_client_policy_skipped_by_default" {
  command = plan

  variables {
    rds_client_security_group_id = "sg-0123456789abcdef0"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client = { enabled = true, namespaces = ["coproc"] }
      }
    }
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 1
    error_message = "listener_rds_client must default to disabled, mirroring listener_rds.enabled."
  }
}

run "listener_rds_client_policy_creates_one_per_namespace" {
  command = plan

  variables {
    rds_client_security_group_id          = "sg-0123456789abcdef0"
    listener_rds_client_security_group_id = "sg-0fedcba9876543210"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client          = { enabled = false }
        listener_rds_client = { enabled = true }
      }
    }
  }

  # Default namespaces: eth-blockchain, polygon-blockchain, gw-blockchain,
  # coproc-admin, monitoring — deliberately excluding coproc.
  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 5
    error_message = "One SecurityGroupPolicy must be created per default listener_rds_client namespace."
  }

  assert {
    condition     = contains(keys(kubernetes_manifest.security_group_policy), "listener-rds-client-eth-blockchain")
    error_message = "Listener SGP must be created in eth-blockchain (one listener per blockchain)."
  }

  assert {
    condition     = !contains(keys(kubernetes_manifest.security_group_policy), "listener-rds-client-coproc")
    error_message = "Listener SGP must NOT be created in coproc: keeping the coprocessor out of the listener DB is the isolation this SG provides."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["listener-rds-client-eth-blockchain"].manifest.metadata.name == "listener-rds-client"
    error_message = "SecurityGroupPolicy name must be 'listener-rds-client'."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["listener-rds-client-eth-blockchain"].manifest.spec.podSelector.matchLabels["network/listener-rds-client"] == "true"
    error_message = "Listener SGP must select on its own label, not network/rds-client."
  }

  assert {
    condition     = kubernetes_manifest.security_group_policy["listener-rds-client-eth-blockchain"].manifest.spec.securityGroups.groupIds[0] == "sg-0fedcba9876543210"
    error_message = "Listener SGP must reference listener_rds_client_security_group_id."
  }
}

# Both policies coexist: distinct names, labels and SGs, no key collisions.
run "both_client_policies_are_independent" {
  command = plan

  variables {
    rds_client_security_group_id          = "sg-0123456789abcdef0"
    listener_rds_client_security_group_id = "sg-0fedcba9876543210"

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client          = { enabled = true, namespaces = ["coproc", "eth-blockchain"] }
        listener_rds_client = { enabled = true, namespaces = ["eth-blockchain"] }
      }
    }
  }

  assert {
    condition     = length(kubernetes_manifest.security_group_policy) == 3
    error_message = "Both policies must coexist without key collisions (2 rds-client + 1 listener-rds-client)."
  }

  assert {
    condition = (
      kubernetes_manifest.security_group_policy["rds-client-eth-blockchain"].manifest.spec.securityGroups.groupIds[0]
      != kubernetes_manifest.security_group_policy["listener-rds-client-eth-blockchain"].manifest.spec.securityGroups.groupIds[0]
    )
    error_message = "The two policies must attach different security groups; sharing one would defeat the isolation."
  }

  assert {
    condition = (
      keys(kubernetes_manifest.security_group_policy["rds-client-eth-blockchain"].manifest.spec.podSelector.matchLabels)[0]
      != keys(kubernetes_manifest.security_group_policy["listener-rds-client-eth-blockchain"].manifest.spec.podSelector.matchLabels)[0]
    )
    error_message = "The two policies must select on different pod labels."
  }
}

run "listener_rds_client_policy_precondition_fires_when_sg_id_is_null" {
  command = plan

  variables {
    listener_rds_client_security_group_id = null

    k8s = {
      enabled = true
      security_group_policies = {
        rds_client          = { enabled = false }
        listener_rds_client = { enabled = true }
      }
    }
  }

  expect_failures = [
    resource.kubernetes_manifest.security_group_policy,
  ]
}

# =============================================================================
#  ConfigMap toggles
#
# db-admin-config and coprocessor-config default to enabled so that existing
# deployments are unaffected. Turning both off lets a caller use this module
# for a narrower slice — e.g. a stack that only declares an ExternalName
# service — without claiming ConfigMaps another deployment owns.
# =============================================================================

run "config_maps_enabled_by_default" {
  command = plan

  variables {
    k8s = { enabled = true }
  }

  assert {
    condition     = length(kubernetes_config_map.db_admin_config) == 1
    error_message = "db-admin-config must still be created by default."
  }

  assert {
    condition = alltrue([
      length(kubernetes_config_map.coprocessor_config) == 5,
      alltrue([
        for ns in ["coproc", "eth-blockchain", "gw-blockchain", "polygon-blockchain", "bnb-blockchain"] :
        contains(keys(kubernetes_config_map.coprocessor_config), ns)
      ]),
    ])
    error_message = "coprocessor-config must default to the five coprocessor namespaces, including BNB."
  }
}

run "config_maps_can_be_disabled_individually" {
  command = plan

  variables {
    k8s = {
      enabled     = true
      config_maps = { db_admin = { enabled = false } }
    }
  }

  assert {
    condition     = length(kubernetes_config_map.db_admin_config) == 0
    error_message = "db-admin-config must not be created when its toggle is off."
  }

  assert {
    condition     = length(kubernetes_config_map.coprocessor_config) == 5
    error_message = "Disabling db_admin must not affect coprocessor-config."
  }
}

run "coprocessor_config_namespaces_are_configurable" {
  command = plan

  variables {
    k8s = {
      enabled     = true
      config_maps = { coprocessor = { namespaces = ["coproc"] } }
    }
  }

  assert {
    condition     = keys(kubernetes_config_map.coprocessor_config) == ["coproc"]
    error_message = "coprocessor-config must honour an explicit namespace list."
  }
}

# The whole point of the toggles: an ExternalName-only deployment.
run "externalname_only_creates_nothing_else" {
  command = plan

  variables {
    k8s = {
      enabled = true

      service_accounts = {
        coprocessor = { enabled = false }
        sns_worker  = { enabled = false }
        db_admin    = { enabled = false }
        tx_sender   = { enabled = false }
        s3_migrate  = { enabled = false }
      }
      storage_classes         = { gp3 = { enabled = false } }
      config_maps             = { db_admin = { enabled = false }, coprocessor = { enabled = false } }
      security_group_policies = { rds_client = { enabled = false } }

      external_name_services = {
        listener-database = {
          endpoint    = "zama-testnet-listener.example.eu-west-1.rds.amazonaws.com:5432"
          annotations = { "tailscale.com/expose" = "true" }
        }
      }
    }
  }

  assert {
    condition     = length(kubernetes_service.external_name) == 1
    error_message = "The requested ExternalName service must be created."
  }

  assert {
    condition = alltrue([
      length(kubernetes_config_map.db_admin_config) == 0,
      length(kubernetes_config_map.coprocessor_config) == 0,
      length(kubernetes_service_account.this) == 0,
      length(kubernetes_storage_class_v1.this) == 0,
      length(kubernetes_manifest.security_group_policy) == 0,
      length(kubernetes_namespace.this) == 0,
    ])
    error_message = "An ExternalName-only deployment must create nothing but the Service."
  }
}

# =============================================================================
#  rds_iam_auth
# =============================================================================

run "rds_iam_auth_can_be_disabled" {
  command = plan

  variables {
    k8s = {
      enabled      = true
      namespaces   = { coproc = {} }
      rds_iam_auth = { enabled = false }
    }
  }

  assert {
    condition     = length(aws_iam_policy.rds_connect) == 0 && length(aws_iam_role.rds_db_client) == 0 && length(kubernetes_service_account.rds_db_client) == 0 && length(aws_iam_role_policy_attachment.rds_connect) == 0
    error_message = "No RDS IAM resources may be created when k8s.rds_iam_auth.enabled = false."
  }

  assert {
    condition     = length(setintersection(keys(kubernetes_config_map.coprocessor_config["coproc"].data), ["DATABASE_RDS_HOSTNAME", "AWS_REGION"])) == 0
    error_message = "DATABASE_RDS_HOSTNAME and AWS_REGION must not be published when k8s.rds_iam_auth.enabled = false."
  }
}

run "rds_iam_auth_is_enabled_by_default" {
  command = plan

  variables {
    k8s = {
      enabled    = true
      namespaces = { coproc = {} }
    }
  }

  assert {
    condition     = strcontains(aws_iam_policy.rds_connect[0].policy, ":dbuser:db-ABCDEFGHIJKLMNOP/coprocessor_user")
    error_message = "The connect policy must target coprocessor_user on the instance resource ID."
  }

  assert {
    condition     = aws_iam_role.rds_db_client[0].name == "coprocessor-db-client-acme-testnet"
    error_message = "The shared client role must be named coprocessor-db-client-<partner_name>-<environment>."
  }

  assert {
    condition = toset(keys(kubernetes_service_account.rds_db_client)) == toset([
      "eth-blockchain/coproc-host-listener", "polygon-blockchain/coproc-host-listener", "bnb-blockchain/coproc-host-listener",
      "gw-blockchain/gw-listener", "coproc/coproc-worker", "coproc/db-migration",
    ])
    error_message = "The default client ServiceAccounts must be created."
  }

  assert {
    condition     = toset(keys(aws_iam_role_policy_attachment.rds_connect)) == toset(["tx-sender", "sns-worker", "db-admin"])
    error_message = "The connect policy must be attached to the tx-sender, sns-worker and db-admin roles."
  }

  assert {
    condition     = kubernetes_config_map.coprocessor_config["coproc"].data["DATABASE_RDS_HOSTNAME"] == "mydb.abc.eu-west-1.rds.amazonaws.com"
    error_message = "DATABASE_RDS_HOSTNAME must be the raw RDS hostname."
  }

  assert {
    condition     = kubernetes_config_map.db_admin_config[0].data["DATABASE_RDS_HOSTNAME"] == "mydb.abc.eu-west-1.rds.amazonaws.com" && contains(keys(kubernetes_config_map.db_admin_config[0].data), "AWS_REGION")
    error_message = "db-admin-config must publish DATABASE_RDS_HOSTNAME and AWS_REGION for db-admin IAM logins."
  }

  assert {
    condition     = contains(keys(kubernetes_config_map.coprocessor_config["coproc"].data), "AWS_REGION")
    error_message = "AWS_REGION must be published for the IAM token region."
  }
}

run "rds_iam_auth_requires_rds_instance_inputs" {
  command = plan

  variables {
    rds_instance_resource_id = null
    rds_instance_hostname    = null
    k8s                      = { enabled = true }
  }

  expect_failures = [aws_iam_policy.rds_connect]
}

# =============================================================================
#  listener_rds_iam_auth
# =============================================================================

run "listener_rds_iam_auth_is_disabled_by_default" {
  command = plan

  variables {
    k8s = {
      enabled    = true
      namespaces = { coproc = {} }
    }
  }

  assert {
    condition     = length(aws_iam_policy.listener_rds_connect) == 0 && length(aws_iam_role.listener_rds_db_client) == 0 && length(kubernetes_service_account.listener_rds_db_client) == 0 && length(aws_iam_role_policy_attachment.listener_rds_connect) == 0
    error_message = "No listener RDS IAM resources may be created unless k8s.listener_rds_iam_auth.enabled = true."
  }
}

run "listener_rds_iam_auth_enabled" {
  command = plan

  variables {
    listener_rds_instance_resource_id = "db-LISTENER0000000"
    k8s = {
      enabled               = true
      namespaces            = { coproc = {} }
      listener_rds_iam_auth = { enabled = true }
    }
  }

  assert {
    condition     = strcontains(aws_iam_policy.listener_rds_connect[0].policy, ":dbuser:db-LISTENER0000000/listener_user")
    error_message = "The listener connect policy must target listener_user on the listener instance resource ID."
  }

  assert {
    condition     = aws_iam_role.listener_rds_db_client[0].name == "listener-db-client-acme-testnet"
    error_message = "The listener client role must be named listener-db-client-<partner_name>-<environment>."
  }

  assert {
    condition = toset(keys(kubernetes_service_account.listener_rds_db_client)) == toset([
      "eth-blockchain/listener", "polygon-blockchain/listener", "bnb-blockchain/listener",
    ])
    error_message = "The default listener client ServiceAccounts must be created."
  }

  assert {
    condition     = toset(keys(aws_iam_role_policy_attachment.listener_rds_connect)) == toset(["db-admin"])
    error_message = "The listener connect policy must be attached to the db-admin role only."
  }

  assert {
    condition     = !strcontains(aws_iam_policy.rds_connect[0].policy, "db-LISTENER0000000")
    error_message = "The coprocessor connect policy must not reach the listener database."
  }
}

run "listener_rds_iam_auth_custom_user_and_service_accounts" {
  command = plan

  variables {
    listener_rds_instance_resource_id = "db-LISTENER0000000"
    k8s = {
      enabled      = true
      rds_iam_auth = { enabled = false }
      listener_rds_iam_auth = {
        enabled                 = true
        db_username             = "listener_app"
        client_service_accounts = [{ namespace = "eth-blockchain", name = "eth-listener" }]
      }
    }
  }

  assert {
    condition     = strcontains(aws_iam_policy.listener_rds_connect[0].policy, ":dbuser:db-LISTENER0000000/listener_app")
    error_message = "The listener connect policy must target the configured db_username."
  }

  assert {
    condition     = toset(keys(kubernetes_service_account.listener_rds_db_client)) == toset(["eth-blockchain/eth-listener"])
    error_message = "Only the configured listener client ServiceAccounts must be created."
  }

  assert {
    condition     = length(aws_iam_policy.rds_connect) == 0
    error_message = "Disabling rds_iam_auth must not affect listener_rds_iam_auth."
  }
}

run "listener_rds_iam_auth_requires_listener_rds_instance_resource_id" {
  command = plan

  variables {
    k8s = {
      enabled               = true
      listener_rds_iam_auth = { enabled = true }
    }
  }

  expect_failures = [aws_iam_policy.listener_rds_connect]
}
