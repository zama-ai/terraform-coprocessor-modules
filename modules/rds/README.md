<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
|------|---------|
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.11 |
| <a name="requirement_aws"></a> [aws](#requirement\_aws) | ~> 6.0 |

## Providers

| Name | Version |
|------|---------|
| <a name="provider_aws"></a> [aws](#provider\_aws) | ~> 6.0 |

## Modules

| Name | Source | Version |
|------|--------|---------|
| <a name="module_rds_instance"></a> [rds\_instance](#module\_rds\_instance) | terraform-aws-modules/rds/aws | ~> 7.1 |

## Resources

| Name | Type |
|------|------|
| [aws_security_group.rds_client](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_security_group.rds_server](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/security_group) | resource |
| [aws_vpc_security_group_egress_rule.rds_client_allow_all](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_egress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.rds_server_from_client](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.rds_server_from_extra_cidrs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |
| [aws_vpc_security_group_ingress_rule.rds_server_from_private_subnets](https://registry.terraform.io/providers/hashicorp/aws/latest/docs/resources/vpc_security_group_ingress_rule) | resource |

## Inputs

| Name | Description | Type | Default | Required |
|------|-------------|------|---------|:--------:|
| <a name="input_environment"></a> [environment](#input\_environment) | Deployment environment (e.g. testnet, mainnet). | `string` | n/a | yes |
| <a name="input_partner_name"></a> [partner\_name](#input\_partner\_name) | Partner identifier, used for resource naming. | `string` | n/a | yes |
| <a name="input_private_subnet_cidr_blocks"></a> [private\_subnet\_cidr\_blocks](#input\_private\_subnet\_cidr\_blocks) | CIDR blocks of private subnets, added as rds\_server SG ingress. Subnet-level fallback for instance types that don't support EKS Security Groups for Pods (e.g. hpc7a). | `list(string)` | `[]` | no |
| <a name="input_private_subnet_ids"></a> [private\_subnet\_ids](#input\_private\_subnet\_ids) | List of private subnet IDs for the RDS subnet group. | `list(string)` | `[]` | no |
| <a name="input_rds"></a> [rds](#input\_rds) | RDS instance configuration. Set enabled = false to skip all RDS resources. | <pre>object({<br/>    enabled = optional(bool, false)<br/><br/>    # Naming<br/>    db_name             = optional(string, null)<br/>    identifier_override = optional(string, null)<br/><br/>    # Engine<br/>    engine         = optional(string, "postgres")<br/>    engine_version = optional(string, "17")<br/><br/>    # Instance<br/>    instance_class        = optional(string, "db.m5.4xlarge")<br/>    allocated_storage     = optional(number, 400)<br/>    max_allocated_storage = optional(number, 1000)<br/>    multi_az              = optional(bool, false)<br/>    port                  = optional(number, 5432)<br/><br/>    # Credentials<br/>    username                            = optional(string, "postgres")<br/>    manage_master_user_password         = optional(bool, true)   # true = Secrets Manager managed (recommended)<br/>    password_wo                         = optional(string, null) # write-only; only used when manage_master_user_password = false<br/>    password_wo_version                 = optional(number, 1)    # increment to rotate a non-managed password<br/>    enable_master_password_rotation     = optional(bool, true)<br/>    master_password_rotation_days       = optional(number, 7)<br/>    iam_database_authentication_enabled = optional(bool, true)<br/><br/>    # Apply instance changes now instead of in the next maintenance window.<br/>    apply_immediately = optional(bool, false)<br/><br/>    # Maintenance & backups<br/>    maintenance_window      = optional(string, "Mon:00:00-Mon:03:00")<br/>    backup_retention_period = optional(number, 30)<br/>    deletion_protection     = optional(bool, true)<br/><br/>    # Monitoring<br/>    monitoring_interval          = optional(number, 60)<br/>    create_monitoring_role       = optional(bool, true)<br/>    monitoring_role_name         = optional(string, null)<br/>    existing_monitoring_role_arn = optional(string, null)<br/><br/>    # Database Insights (formerly Performance Insights)<br/>    # Standard mode retains 7 days free; advanced mode retains 15 months and is<br/>    # billed per vCPU. Valid retention values: 7, 31 * n (n = 1..23), or 731.<br/>    performance_insights_enabled          = optional(bool, false)<br/>    performance_insights_retention_period = optional(number, 7)<br/>    performance_insights_kms_key_id       = optional(string, null)<br/>    database_insights_mode                = optional(string, null)<br/><br/>    # Parameters<br/>    # NOTE: rds.force_ssl = 0 is a temporary workaround for binary issues with<br/>    # SSL connections; remove once resolved.<br/>    parameters = optional(list(object({<br/>      name  = string<br/>      value = string<br/>    })), [{ name = "rds.force_ssl", value = "0" }])<br/><br/>    # Security group<br/>    # Break-glass CIDR ingress on the RDS server SG. Pod-originated traffic<br/>    # should rely on the rds_client SG attached via SecurityGroupPolicy; only<br/>    # use this for one-off bastion / migration access.<br/>    additional_allowed_cidr_blocks = optional(list(string), [])<br/>  })</pre> | <pre>{<br/>  "enabled": false<br/>}</pre> | no |
| <a name="input_vpc_id"></a> [vpc\_id](#input\_vpc\_id) | VPC ID to deploy RDS into. | `string` | `null` | no |

## Outputs

| Name | Description |
|------|-------------|
| <a name="output_db_instance_address"></a> [db\_instance\_address](#output\_db\_instance\_address) | The hostname of the RDS instance (without port). |
| <a name="output_db_instance_arn"></a> [db\_instance\_arn](#output\_db\_instance\_arn) | The ARN of the RDS instance. |
| <a name="output_db_instance_endpoint"></a> [db\_instance\_endpoint](#output\_db\_instance\_endpoint) | The connection endpoint of the RDS instance (host:port). |
| <a name="output_db_instance_identifier"></a> [db\_instance\_identifier](#output\_db\_instance\_identifier) | The RDS instance identifier. |
| <a name="output_db_instance_name"></a> [db\_instance\_name](#output\_db\_instance\_name) | The name of the default database. |
| <a name="output_db_instance_port"></a> [db\_instance\_port](#output\_db\_instance\_port) | The port the RDS instance is listening on. |
| <a name="output_db_instance_resource_id"></a> [db\_instance\_resource\_id](#output\_db\_instance\_resource\_id) | The RDS instance resource ID, used in rds-db:connect ARNs for IAM database authentication. |
| <a name="output_rds_client_security_group_id"></a> [rds\_client\_security\_group\_id](#output\_rds\_client\_security\_group\_id) | ID of the rds-client SG attached to pods (via SecurityGroupPolicy) that need DB access. |
| <a name="output_rds_master_secret_arn"></a> [rds\_master\_secret\_arn](#output\_rds\_master\_secret\_arn) | ARN of the Secrets Manager secret containing the RDS master user password. Null when manage\_master\_user\_password = false or rds.enabled = false. |
| <a name="output_rds_server_security_group_id"></a> [rds\_server\_security\_group\_id](#output\_rds\_server\_security\_group\_id) | ID of the rds-server SG attached to the RDS instance. |
<!-- END_TF_DOCS -->
