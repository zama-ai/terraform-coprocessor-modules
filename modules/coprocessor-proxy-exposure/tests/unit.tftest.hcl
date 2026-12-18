mock_provider "aws" {
  # The AWS provider knows the certificate's domain_validation_options at plan time;
  # a mock leaves them unknown unless its values apply during plan.
  override_during = plan

  mock_resource "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:eu-west-1:123456789012:certificate/abc"
      domain_validation_options = [{
        domain_name           = "coprocessor-proxy.acme.example.com"
        resource_record_name  = "_x.coprocessor-proxy.acme.example.com."
        resource_record_type  = "CNAME"
        resource_record_value = "_y.acm-validations.aws."
      }]
    }
  }
  mock_resource "aws_acm_certificate_validation" {
    defaults = { certificate_arn = "arn:aws:acm:eu-west-1:123456789012:certificate/abc" }
  }
  mock_resource "aws_lb" {
    defaults = { arn = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:loadbalancer/app/x/1", arn_suffix = "app/x/1", dns_name = "x.elb.amazonaws.com", zone_id = "Z1" }
  }
  mock_resource "aws_lb_target_group" {
    defaults = { arn = "arn:aws:elasticloadbalancing:eu-west-1:123456789012:targetgroup/x/1", arn_suffix = "targetgroup/x/1" }
  }
  mock_resource "aws_wafv2_web_acl" {
    defaults = { arn = "arn:aws:wafv2:eu-west-1:123456789012:regional/webacl/x/1" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::x" }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = { arn = "arn:aws:logs:eu-west-1:123456789012:log-group:x" }
  }
  mock_resource "aws_cloudwatch_log_delivery_destination" {
    defaults = { arn = "arn:aws:logs:eu-west-1:123456789012:delivery-destination:x" }
  }
  mock_data "aws_caller_identity" {
    defaults = { account_id = "123456789012" }
  }
  mock_data "aws_partition" {
    defaults = { partition = "aws" }
  }
  mock_data "aws_region" {
    defaults = { region = "eu-west-1" }
  }
  mock_data "aws_vpc" {
    defaults = {
      cidr_block_associations = [{ association_id = "a", cidr_block = "10.0.0.0/16", state = "associated" }]
    }
  }
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" }
  }
}

mock_provider "kubernetes" {}

# Shared defaults across all runs — individual runs may override.
variables {
  name        = "coprocessor-proxy"
  domain_name = "coprocessor-proxy.acme.example.com"
  vpc_id      = "vpc-1"
  subnet_ids  = ["subnet-a", "subnet-b"]
  namespace   = "coproc"
  # Must match the coprocessor chart's Service name, <release>-coprocessor-proxy.
  service_name = "coprocessor-coprocessor-proxy"
}

# =============================================================================
#  The core accepts the coprocessor-proxy settings
# =============================================================================

run "plans_with_logs_and_alarms" {
  command = plan

  variables {
    allowed_ipv4_addresses = ["203.0.113.10", "203.0.113.11"]
    enable_waf_metrics     = true
    enable_access_logs     = true
    enable_waf_logs        = true
    log_destination        = "cloudwatch"
    log_retention_days     = 14
    enable_alarms          = true
    alarm_actions          = ["arn:aws:sns:eu-west-1:123456789012:alerts"]
  }

  assert {
    condition     = output.fqdn == "coprocessor-proxy.acme.example.com"
    error_message = "Without route53_zone_id, fqdn must be domain_name."
  }
}

# =============================================================================
#  WAF per-IP limit
# =============================================================================

run "waf_limit_follows_the_proxy_per_signer_limit" {
  command = plan

  assert {
    condition     = output.waf_rate_limit == 24000
    error_message = "The default WAF limit must be 2 x 200 req/s x 60 s for one replica and one signer."
  }
}

run "waf_limit_scales_with_replicas" {
  command = plan

  variables {
    proxy_replicas = 2
  }

  assert {
    condition     = output.waf_rate_limit == 48000
    error_message = "The WAF limit must scale with proxy_replicas."
  }
}

# =============================================================================
#  Input validation
# =============================================================================

run "rejects_a_cidr_in_allowed_ipv4_addresses" {
  command = plan

  variables {
    allowed_ipv4_addresses = ["203.0.113.0/24"]
  }

  expect_failures = [var.allowed_ipv4_addresses]
}
