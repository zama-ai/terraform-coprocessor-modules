mock_provider "aws" {
  # Flow logs to CloudWatch (the default) create an IAM role whose policy
  # must be valid JSON.
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:eu-west-1:123456789012:log-group:mock" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::123456789012:role/mock" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::123456789012:policy/mock" }
  }
}

# Shared defaults across all runs.
# Explicit availability_zones bypass data.aws_availability_zones so the mock
# provider's empty-list response never comes into play for most tests.
variables {
  partner_name     = "acme"
  environment      = "mainnet"
  eks_cluster_name = "acme-mainnet"
  enable_karpenter = false

  vpc = {
    cidr                     = "10.0.0.0/16"
    availability_zones       = ["eu-west-1a", "eu-west-1b"]
    private_subnet_cidr_mask = 24
    public_subnet_cidr_mask  = 24
  }

  additional_subnets = { enabled = false }
}

# =============================================================================
#  Additional subnets — enabled / disabled
# =============================================================================

run "no_additional_subnets_by_default" {
  command = plan

  assert {
    condition     = length(aws_subnet.additional) == 0
    error_message = "No additional subnets must be created when additional_subnets.enabled = false."
  }

  assert {
    condition     = length(aws_route_table_association.additional) == 0
    error_message = "No route table associations must be created when additional_subnets.enabled = false."
  }
}

# Absorbs AZ-assignment assertions (previously a separate test).
run "additional_subnets_one_per_az" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = false
    }
  }

  assert {
    condition     = length(aws_subnet.additional) == 2
    error_message = "One additional subnet must be created per AZ."
  }

  assert {
    condition     = length(aws_route_table_association.additional) == 2
    error_message = "One route table association must be created per additional subnet."
  }

  assert {
    condition     = aws_subnet.additional[0].availability_zone == "eu-west-1a"
    error_message = "First additional subnet must be placed in the first AZ."
  }

  assert {
    condition     = aws_subnet.additional[1].availability_zone == "eu-west-1b"
    error_message = "Second additional subnet must be placed in the second AZ."
  }
}

# =============================================================================
#  CIDR calculation
#
# Shared inputs: cidr = "10.0.0.0/16", private_mask = 24, public_mask = 24,
#                azs = ["eu-west-1a", "eu-west-1b"]
#
# private_newbits         = 24 - 16 = 8
# public_newbits          = 24 - 16 = 8
# public_start_index      = 2 * pow(2, 8-8) = 2
# additional_newbits      = 20 - 16 = 4    (cidr_mask = 20)
# additional_start_index  = ceil((2+2) / pow(2, 8-4)) = ceil(4/16) = 1
#
# additional[0]: cidrsubnet("10.0.0.0/16", 4, 1) = "10.0.16.0/20"
# additional[1]: cidrsubnet("10.0.0.0/16", 4, 2) = "10.0.32.0/20"
# =============================================================================

run "additional_subnet_cidrs_calculated_correctly" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = false
    }
  }

  assert {
    condition     = aws_subnet.additional[0].cidr_block == "10.0.16.0/20"
    error_message = "First additional subnet CIDR must be 10.0.16.0/20."
  }

  assert {
    condition     = aws_subnet.additional[1].cidr_block == "10.0.32.0/20"
    error_message = "Second additional subnet CIDR must be 10.0.32.0/20."
  }
}

# =============================================================================
#  Additional subnet name tags
# =============================================================================

run "additional_subnet_name_tag_includes_az" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = false
    }
  }

  assert {
    condition     = aws_subnet.additional[0].tags["Name"] == "acme-mainnet-additional-eu-west-1a"
    error_message = "Additional subnet Name tag must include partner_name, environment, and AZ."
  }
}

# =============================================================================
#  EKS / Karpenter subnet tags
# =============================================================================

run "no_eks_tags_when_expose_for_eks_false" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = false
    }
  }

  assert {
    condition     = !contains(keys(aws_subnet.additional[0].tags), "karpenter.sh/discovery")
    error_message = "karpenter.sh/discovery tag must not be set when expose_for_eks = false."
  }

  assert {
    condition     = !contains(keys(aws_subnet.additional[0].tags), "kubernetes.io/role/cni")
    error_message = "kubernetes.io/role/cni tag must not be set when expose_for_eks = false."
  }
}

run "eks_tags_applied_when_expose_for_eks_true" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = true
    }
  }

  assert {
    condition     = aws_subnet.additional[0].tags["karpenter.sh/discovery"] == "acme-mainnet"
    error_message = "karpenter.sh/discovery tag must equal the EKS cluster name when expose_for_eks = true."
  }

  assert {
    condition     = aws_subnet.additional[0].tags["kubernetes.io/role/cni"] == "1"
    error_message = "kubernetes.io/role/cni tag must be set when expose_for_eks = true."
  }
}

# =============================================================================
#  ELB role tags (only applied when expose_for_eks = true)
# =============================================================================

run "internal_elb_tag_when_elb_role_internal" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = true
      elb_role       = "internal"
    }
  }

  assert {
    condition     = aws_subnet.additional[0].tags["kubernetes.io/role/internal-elb"] == "1"
    error_message = "kubernetes.io/role/internal-elb tag must be set when elb_role = 'internal'."
  }

  assert {
    condition     = !contains(keys(aws_subnet.additional[0].tags), "kubernetes.io/role/elb")
    error_message = "kubernetes.io/role/elb tag must not be set when elb_role = 'internal'."
  }
}

run "public_elb_tag_when_elb_role_public" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = true
      elb_role       = "public"
    }
  }

  assert {
    condition     = aws_subnet.additional[0].tags["kubernetes.io/role/elb"] == "1"
    error_message = "kubernetes.io/role/elb tag must be set when elb_role = 'public'."
  }

  assert {
    condition     = !contains(keys(aws_subnet.additional[0].tags), "kubernetes.io/role/internal-elb")
    error_message = "kubernetes.io/role/internal-elb tag must not be set when elb_role = 'public'."
  }
}

# =============================================================================
#  User-supplied extra tags on additional subnets
# =============================================================================

run "user_tags_merged_onto_additional_subnets" {
  command = plan

  variables {
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = false
      tags           = { Purpose = "cni-additional", Team = "platform" }
    }
  }

  assert {
    condition     = aws_subnet.additional[0].tags["Purpose"] == "cni-additional"
    error_message = "User-supplied Purpose tag must be present on additional subnets."
  }

  assert {
    condition     = aws_subnet.additional[0].tags["Team"] == "platform"
    error_message = "User-supplied Team tag must be present on additional subnets."
  }
}

# =============================================================================
#  AZ auto-detection via data source — capped at 3
#
# When availability_zones = [], the module slices data.aws_availability_zones.
# Simulating 4 AZs verifies both that detection works and that the cap is enforced.
# =============================================================================

run "az_auto_detection_capped_at_three" {
  command = plan

  variables {
    vpc = {
      cidr                     = "10.0.0.0/16"
      availability_zones       = []
      private_subnet_cidr_mask = 24
      public_subnet_cidr_mask  = 24
    }
    additional_subnets = {
      enabled        = true
      cidr_mask      = 20
      expose_for_eks = false
    }
  }

  override_data {
    target = data.aws_availability_zones.available
    values = { names = ["eu-west-1a", "eu-west-1b", "eu-west-1c", "eu-west-1d"] }
  }

  assert {
    condition     = length(aws_subnet.additional) == 3
    error_message = "AZ auto-detection must be capped at 3 even when more AZs are available."
  }
}

# =============================================================================
#  Additional-subnet AZ override — decouple new AZs from the VPC's main AZ set
# =============================================================================

run "additional_subnets_az_override_creates_one_subnet_in_listed_az" {
  command = plan

  variables {
    additional_subnets = {
      enabled                                   = true
      cidr_mask                                 = 22
      availability_zones_for_additional_subnets = ["eu-west-1c"]
      expose_for_eks                            = true
    }
  }

  assert {
    condition     = length(aws_subnet.additional) == 1
    error_message = "AZ override must produce exactly one additional subnet for a single-AZ override list."
  }

  assert {
    condition     = aws_subnet.additional[0].availability_zone == "eu-west-1c"
    error_message = "Additional subnet must be placed in the override-listed AZ, not the VPC's main AZs."
  }
}

# =============================================================================
#  Flow logs
# =============================================================================

run "flow_logs_to_cloudwatch_by_default" {
  command = apply

  assert {
    condition     = module.vpc.vpc_flow_log_id != null
    error_message = "A VPC flow log must be created by default."
  }

  assert {
    condition     = module.vpc.vpc_flow_log_destination_type == "cloud-watch-logs"
    error_message = "Flow logs must go to CloudWatch when no destination ARN is set."
  }

  assert {
    condition     = module.vpc.vpc_flow_log_cloudwatch_iam_role_arn != null && module.vpc.vpc_flow_log_cloudwatch_iam_role_arn != ""
    error_message = "The module must create the IAM role that delivers flow logs to CloudWatch."
  }
}

run "flow_logs_to_s3_when_destination_arn_set" {
  command = apply

  variables {
    vpc = {
      cidr                     = "10.0.0.0/16"
      availability_zones       = ["eu-west-1a", "eu-west-1b"]
      private_subnet_cidr_mask = 24
      public_subnet_cidr_mask  = 24
      flow_log_destination_arn = "arn:aws:s3:::acme-flow-logs"
    }
  }

  assert {
    condition     = module.vpc.vpc_flow_log_destination_type == "s3"
    error_message = "Flow logs must go to S3 when a destination ARN is set."
  }

  assert {
    condition     = module.vpc.vpc_flow_log_destination_arn == "arn:aws:s3:::acme-flow-logs"
    error_message = "Flow logs must use the given S3 destination ARN."
  }
}

run "flow_logs_disabled" {
  command = apply

  variables {
    vpc = {
      cidr                     = "10.0.0.0/16"
      availability_zones       = ["eu-west-1a", "eu-west-1b"]
      private_subnet_cidr_mask = 24
      public_subnet_cidr_mask  = 24
      flow_log_enabled         = false
    }
  }

  assert {
    condition     = module.vpc.vpc_flow_log_id == null
    error_message = "No VPC flow log must be created when flow_log_enabled = false."
  }
}
