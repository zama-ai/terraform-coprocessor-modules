# The ALB, WAF, logs and alarms live in the proxy-exposure core of terraform-mpc-modules,
# shared with the kms-connector proxy exposure. This wrapper sets what belongs to the
# coprocessor-proxy.
module "core" {
  source = "git::https://github.com/zama-ai/terraform-mpc-modules.git//modules/proxy-exposure?ref=58eaf1b0491bcee7f4ed5ce6f902bdaaeb32b325"

  name                                  = var.name
  domain_name                           = var.domain_name
  route53_zone_id                       = var.route53_zone_id
  vpc_id                                = var.vpc_id
  subnet_ids                            = var.subnet_ids
  allowed_ipv4_addresses                = var.allowed_ipv4_addresses
  namespace                             = var.namespace
  service_name                          = var.service_name
  manage_namespace_readiness_gate_label = var.manage_namespace_readiness_gate_label

  proxy_description  = "coprocessor-proxy"
  client_description = "KMS operators"

  # Container ports of the coprocessor chart (coprocessorProxy.ports.https and .healthcheck).
  # The Service exposes them under the same numbers.
  proxy_port        = 8443
  health_check_port = 8080
  health_check_path = "/healthz"

  # Above the KMS worker's 90 s pooled-connection idle close (reqwest default) and its
  # 20 s PRF retrieval deadline, below the proxy's 120 s client idle timeout.
  idle_timeout = 100

  # The chart's 10 s shutdown delay plus the proxy's 120 s prf-service response timeout.
  deregistration_delay = 130

  # The proxy's only route, GET and HEAD. The proxy checks the canonical form itself.
  allowed_routes = [
    { method = "GET", path_regex = "^/v1/prf/[0-9]+/labels/[0-9a-f]{64}/[0-9]+$" },
    { method = "HEAD", path_regex = "^/v1/prf/[0-9]+/labels/[0-9a-f]{64}/[0-9]+$" },
  ]

  rate_limited_error_code = "concurrency_limited"

  # The KMS worker's HTTP client sends no User-Agent.
  common_rule_set_rules_to_count = ["NoUserAgent_HEADER"]

  proxy_rate_limit_per_second = var.proxy_rate_limit_per_second
  proxy_replicas              = var.proxy_replicas
  signers_per_ip              = var.signers_per_ip
  rate_limit_action           = var.rate_limit_action
  common_rule_set_action      = var.common_rule_set_action

  enable_waf_metrics        = var.enable_waf_metrics
  enable_access_logs        = var.enable_access_logs
  enable_waf_logs           = var.enable_waf_logs
  log_destination           = var.log_destination
  log_retention_days        = var.log_retention_days
  force_destroy_log_buckets = var.force_destroy_log_buckets

  enable_alarms                        = var.enable_alarms
  alarm_actions                        = var.alarm_actions
  waf_blocked_requests_alarm_threshold = var.waf_blocked_requests_alarm_threshold
  alb_5xx_alarm_threshold              = var.alb_5xx_alarm_threshold

  tags = var.tags
}
