# ***************************************
#  Locals
# ***************************************
locals {
  oidc_provider_id = replace(var.oidc_provider_arn, "/^.*oidc-provider\\//", "")

  # ── Baked-in Helm values strings ────────────────────────────────────────────
  metrics_server_base_values = <<-YAML
    image:
      repository: hub.zama.org/zama-protocol/zama.ai/metrics-server
      tag: ${var.defaults.metrics_server.image_tag}
    imagePullSecrets:
      - name: registry-credentials
  YAML

  karpenter_base_values = <<-YAML
    logLevel: info

    replicas: 1
    dnsPolicy: Default

    settings:
      featureGates:
        # Enables spec.replicas so Karpenter maintains the configured fixed GPU node count.
        staticCapacity: ${var.defaults.karpenter_nodepools.enabled && var.defaults.karpenter_nodepools.gpu.enabled}

    nodeSelector:
      karpenter.sh/controller: "true"
    tolerations:
      - key: "karpenter.sh/controller"
        operator: "Equal"
        value: "true"
        effect: "NoSchedule"

    serviceAccount:
      create: true
      name: karpenter

    controller:
      image:
        repository: hub.zama.org/zama-protocol/zama.ai/karpenter
        tag: ${var.defaults.karpenter.controller_image_tag}
        digest: ""
      resources:
        requests:
          cpu: 1
          memory: 1Gi
        limits:
          cpu: 1
          memory: 1Gi
      healthProbe:
        port: 8081
      startupProbe:
        httpGet:
          path: /healthz
          port: 8081
        initialDelaySeconds: 30
        periodSeconds: 10
        timeoutSeconds: 5
        failureThreshold: 18

    imagePullSecrets:
      - name: registry-credentials

    webhook:
      enabled: true
  YAML

  # __partner__ and __network__ placeholders are substituted by resolved_helm_values.
  k8s_monitoring_base_values = <<-YAML
    global:
      scrapeInterval: 10m
      imagePullSecrets:
        - name: registry-credentials

    alloy-operator:
      image:
        registry: hub.zama.org
        repository: zama-protocol/zama.ai/grafana-alloy-operator
        tag: ${var.defaults.k8s_monitoring.alloy_operator_image_tag}
        pullSecrets:
          - name: registry-credentials

    # Tolerate the karpenter.sh/nodepool taint so the Alloy DaemonSets schedule
    # on Karpenter-provisioned nodes (where application pods run) and capture
    # node-local logs/metrics. Without this, only untainted controller nodes
    # are covered and application logs never reach Loki.
    collectors:
      alloy-metrics:
        controller:
          tolerations:
            - key: karpenter.sh/nodepool
              operator: Exists
              effect: NoSchedule
        image:
          registry: hub.zama.org
          repository: zama-protocol/zama.ai/grafana-alloy
          tag: ${var.defaults.k8s_monitoring.alloy_image_tag}
          pullSecrets:
            - name: registry-credentials
      alloy-logs:
        controller:
          tolerations:
            - key: karpenter.sh/nodepool
              operator: Exists
              effect: NoSchedule
        presets:
          - filesystem-log-reader
        image:
          registry: hub.zama.org
          repository: zama-protocol/zama.ai/grafana-alloy
          tag: ${var.defaults.k8s_monitoring.alloy_image_tag}
          pullSecrets:
            - name: registry-credentials
      alloy-receiver:
        controller:
          tolerations:
            - key: karpenter.sh/nodepool
              operator: Exists
              effect: NoSchedule
        image:
          registry: hub.zama.org
          repository: zama-protocol/zama.ai/grafana-alloy
          tag: ${var.defaults.k8s_monitoring.alloy_image_tag}
          pullSecrets:
            - name: registry-credentials

    telemetryServices:
      kube-state-metrics:
        deploy: true
      node-exporter:
        deploy: true
        image:
          registry: hub.zama.org
          repository: zama-protocol/zama.ai/prometheus-node-exporter
          tag: ${var.defaults.k8s_monitoring.node_exporter_image_tag}
        imagePullSecrets:
          - name: registry-credentials

    clusterMetrics:
      enabled: true
      collector: alloy-metrics

    prometheusOperatorObjects:
      enabled: true
      collector: alloy-metrics
      serviceMonitors:
        enabled: true
        namespaces:
          - monitoring
          - coproc
          - gw-blockchain
          - eth-blockchain
          - polygon-blockchain
          - bnb-blockchain
          - kube-system
        extraDiscoveryRules: |
          rule {
            source_labels = ["job"]
            regex = "serviceMonitor/(coproc|kube-system|[^/]+-blockchain)/.+|serviceMonitor/monitoring/(prometheus-rds-exporter|prometheus-postgres-exporter|coprocessor-sql-exporter)[^/]*/.+"
            action = "keep"
          }
      podMonitors:
        namespaces:
          - coproc
          - gw-blockchain
          - eth-blockchain
          - polygon-blockchain
          - bnb-blockchain
      probes:
        namespaces:
          - coproc
          - gw-blockchain
          - eth-blockchain
          - polygon-blockchain
          - bnb-blockchain

    podLogsViaLoki:
      enabled: true
      collector: alloy-logs
      # Read each new log file from the start. The chart default (true) skips
      # what a pod writes before Alloy discovers it, which loses short-lived
      # init containers and the start of every Job's logs.
      onlyGatherNewLogLines: false
      namespaces:
        - coproc-admin
        - coproc
        - gw-blockchain
        - eth-blockchain
        - polygon-blockchain
        - bnb-blockchain

    applicationObservability:
      enabled: true
      collector: alloy-receiver
      receivers:
        otlp:
          grpc:
            enabled: true
            port: 4317
          http:
            enabled: false
      # Stamp cluster/partner/network resource attributes onto traces so Tempo
      # data can be scoped per coprocessor instance, mirroring the extraLabels
      # on the metrics and logs destinations below. cluster matches the
      # cluster.name injected via set_computed ("<partner>-<environment>").
      traces:
        transforms:
          resource:
            - set(attributes["cluster"], "__partner__-__network__")
            - set(attributes["partner"], "__partner__")
            - set(attributes["network"], "__network__")

    destinations:
      grafana-cloud-metrics:
        type: prometheus
        url: ${var.defaults.k8s_monitoring.prometheus_url}
        extraLabels:
          partner: __partner__
          network: __network__
        auth:
          type: basic
          usernameKey: prometheus-username
          passwordKey: prometheus-password
        secret:
          create: false
          name: grafana-cloud-credentials
          namespace: monitoring

      grafana-cloud-logs:
        type: loki
        url: ${var.defaults.k8s_monitoring.loki_url}
        extraLabels:
          partner: __partner__
          network: __network__
        auth:
          type: basic
          usernameKey: loki-username
          passwordKey: loki-password
        secret:
          create: false
          name: grafana-cloud-credentials
          namespace: monitoring

      grafana-cloud-traces:
        type: otlp
        url: ${var.defaults.k8s_monitoring.otlp_url}
        protocol: http
        auth:
          type: basic
          usernameKey: otlp-username
          passwordKey: otlp-password
        secret:
          create: false
          name: grafana-cloud-credentials
          namespace: monitoring
  YAML

  prometheus_rds_exporter_base_values = <<-YAML
    replicaCount: 1

    resources:
      requests:
        cpu: 100m
        memory: 128Mi
      limits:
        cpu: 500m
        memory: 256Mi

    serviceAccount:
      create: false
      name: prometheus-rds-exporter

    serviceMonitor:
      enabled: true
      relabelings:
        - action: replace
          targetLabel: network

    config:
      metrics-path: /metrics
      listen-address: ":9043"
      enable-otel-traces: false
      collect-instance-metrics: true
      collect-instance-tags: true
      collect-instance-types: true
      collect-logs-size: true
      collect-serverless-logs-size: false
      collect-maintenances: true
      collect-quotas: true
      collect-usages: true
  YAML

  coprocessor_sql_exporter_base_values = <<-YAML
    sql-exporter:
      image:
        repository: hub.zama.org/zama-protocol/zama.ai/sql_exporter
        tag: "${var.defaults.coprocessor_sql_exporter.image_tag}"
      imagePullSecrets:
        - name: registry-credentials

      serviceMonitor:
        enabled: true
        interval: 30s
        relabelings:
          - action: replace
            targetLabel: network
            replacement: __network__
  YAML

  prometheus_postgres_exporter_base_values = <<-YAML
    replicaCount: 1

    automountServiceAccountToken: false

    image:
      registry: hub.zama.org
      repository: zama-protocol/zama.ai/prometheus-postgres-exporter
      tag: ${var.defaults.prometheus_postgres_exporter.image_tag}
      pullSecrets:
        - registry-credentials

    serviceAccount:
      create: true

    podSecurityContext:
      runAsGroup: 1001
      runAsUser: 1001
      runAsNonRoot: true
      seccompProfile:
        type: RuntimeDefault

    securityContext:
      allowPrivilegeEscalation: false
      capabilities:
        drop:
          - ALL
      privileged: false
      readOnlyRootFilesystem: true

    serviceMonitor:
      enabled: true
      relabelings:
        - action: replace
          targetLabel: network

    config:
      datasourceSecret:
        name: postgres-exporter-config
        key: DATA_SOURCE_NAME

    prometheusRule:
      enabled: false
  YAML

  # ── Baked-in manifests for karpenter-nodepools ───────────────────────────────
  # Bottlerocket NVIDIA device-plugin settings: https://bottlerocket.dev/en/os/1.62.x/api/settings/kubelet-device-plugins/
  karpenter_gpu_user_data_by_strategy = {
    mig          = <<-TOML
      [settings.kubelet-device-plugins.nvidia]
      device-partitioning-strategy = "mig"
      device-sharing-strategy = "none"

      [settings.kubelet-device-plugins.nvidia.mig.profile]
      "h100.80gb" = "${var.defaults.karpenter_nodepools.gpu.sharing_replicas}"
    TOML
    mps          = <<-TOML
      [settings.kubelet-device-plugins.nvidia]
      device-partitioning-strategy = "none"
      device-sharing-strategy = "mps"

      [settings.kubelet-device-plugins.nvidia.mps]
      replicas = ${var.defaults.karpenter_nodepools.gpu.sharing_replicas}
      rename-by-default = false
    TOML
    time-slicing = <<-TOML
      [settings.kubelet-device-plugins.nvidia]
      device-partitioning-strategy = "none"
      device-sharing-strategy = "time-slicing"

      [settings.kubelet-device-plugins.nvidia.time-slicing]
      replicas = ${var.defaults.karpenter_nodepools.gpu.sharing_replicas}
      rename-by-default = false
      fail-requests-greater-than-one = true
    TOML
  }

  karpenter_gpu_user_data = local.karpenter_gpu_user_data_by_strategy[var.defaults.karpenter_nodepools.gpu.sharing_strategy]

  karpenter_ec2nodeclass = <<-YAML
    apiVersion: karpenter.k8s.aws/v1
    kind: EC2NodeClass
    metadata:
      name: default
    spec:
      amiSelectorTerms:
        - alias: al2023@latest
      role: __node_role__
      subnetSelectorTerms:
        - tags:
            karpenter.sh/discovery: __cluster_name__
      securityGroupSelectorTerms:
        - tags:
            karpenter.sh/discovery: __cluster_name__
      blockDeviceMappings:
        - deviceName: /dev/xvda
          ebs:
            volumeType: gp3
            volumeSize: 100Gi
            iops: 3000
            throughput: 125
            deleteOnTermination: true
      tags:
        karpenter.sh/discovery: __cluster_name__
  YAML

  karpenter_ec2nodeclass_gpu = <<-YAML
    apiVersion: karpenter.k8s.aws/v1
    kind: EC2NodeClass
    metadata:
      name: coprocessor-gpu
    spec:
      amiFamily: Bottlerocket
      amiSelectorTerms:
        # The Bottlerocket alias discovers the NVIDIA SSM variant: https://github.com/aws/karpenter-provider-aws/blob/v1.11.0/pkg/providers/amifamily/bottlerocket.go#L53-L82
        - alias: bottlerocket@latest
      role: __node_role__
      subnetSelectorTerms:
        - tags:
            karpenter.sh/discovery: __cluster_name__
      securityGroupSelectorTerms:
        - tags:
            karpenter.sh/discovery: __cluster_name__
      blockDeviceMappings:
        - deviceName: /dev/xvda
          ebs:
            volumeType: gp3
            volumeSize: 4Gi
            encrypted: true
            deleteOnTermination: true
        - deviceName: /dev/xvdb
          ebs:
            volumeType: gp3
            volumeSize: 100Gi
            iops: 3000
            throughput: 125
            encrypted: true
            deleteOnTermination: true
      userData: |
        ${indent(8, trimspace(local.karpenter_gpu_user_data))}
      tags:
        karpenter.sh/discovery: __cluster_name__
  YAML

  karpenter_nodepool_coprocessor = <<-YAML
    apiVersion: karpenter.sh/v1
    kind: NodePool
    metadata:
      name: coprocessor-pool
    spec:
      template:
        spec:
          nodeClassRef:
            group: karpenter.k8s.aws
            kind: EC2NodeClass
            name: default
          taints:
            - key: karpenter.sh/nodepool
              value: coprocessor-pool
              effect: NoSchedule
          requirements:
            - key: karpenter.sh/capacity-type
              operator: In
              values: ["on-demand"]
            - key: kubernetes.io/arch
              operator: In
              values: ["amd64"]
            - key: node.kubernetes.io/instance-type
              operator: In
              values: ["hpc7a.96xlarge"]
      limits:
        cpu: "2500"
        memory: 8000Gi
      disruption:
        # Wait 12 hours after a pod is added to or removed from a node before
        # considering consolidation. CPU activity does not reset this timer.
        consolidationPolicy: WhenEmptyOrUnderutilized
        consolidateAfter: 12h
        budgets:
          - nodes: "1"
  YAML

  karpenter_nodepool_services = <<-YAML
    apiVersion: karpenter.sh/v1
    kind: NodePool
    metadata:
      name: zws-pool
    spec:
      template:
        spec:
          nodeClassRef:
            group: karpenter.k8s.aws
            kind: EC2NodeClass
            name: default
          taints:
            - key: karpenter.sh/nodepool
              value: zws-pool
              effect: NoSchedule
          requirements:
            - key: karpenter.sh/capacity-type
              operator: In
              values: ["on-demand"]
            - key: kubernetes.io/arch
              operator: In
              values: ["amd64"]
            - key: node.kubernetes.io/instance-type
              operator: In
              values: ["m6i.large", "m6i.xlarge", "m6i.4xlarge"]
      limits:
        cpu: "800"
        memory: 1200Gi
      disruption:
        consolidationPolicy: WhenEmptyOrUnderutilized
        consolidateAfter: 1m
        budgets:
          - nodes: "1"
  YAML

  karpenter_nodepool_gpu = <<-YAML
    apiVersion: karpenter.sh/v1
    kind: NodePool
    metadata:
      name: coprocessor-gpu
    spec:
      replicas: ${var.defaults.karpenter_nodepools.gpu.node_count}
      template:
        metadata:
          labels:
            team: zws
            workload: coprocessor-gpu
            zama.ai/gpu-sharing-strategy: ${var.defaults.karpenter_nodepools.gpu.sharing_strategy}
        spec:
          expireAfter: Never
          nodeClassRef:
            group: karpenter.k8s.aws
            kind: EC2NodeClass
            name: coprocessor-gpu
          taints:
            - key: karpenter.sh/nodepool
              value: coprocessor-gpu
              effect: NoSchedule
          requirements:
            - key: karpenter.sh/capacity-type
              operator: In
              values: ["${var.defaults.karpenter_nodepools.gpu.capacity_type}"]
            - key: kubernetes.io/arch
              operator: In
              values: ["amd64"]
            - key: node.kubernetes.io/instance-type
              operator: In
              values: ["p5.4xlarge"]
      limits:
        nodes: "${var.defaults.karpenter_nodepools.gpu.node_count}"
      disruption:
        budgets:
          - nodes: "1"
            reasons: ["Drifted"]
  YAML

  # ── Built-in application objects ─────────────────────────────────────────────
  # Each object uses all fields explicitly so merge() produces a consistent type.
  builtin_karpenter_nodepools = {
    namespace       = { name = "karpenter", create = false }
    service_account = null
    irsa            = { enabled = false, role_name = null, policy_statements = [] }
    helm_chart      = null
    additional_manifests = {
      enabled = true
      manifests = merge(
        {
          ec2nodeclass         = local.karpenter_ec2nodeclass
          nodepool-coprocessor = local.karpenter_nodepool_coprocessor
          nodepool-services    = local.karpenter_nodepool_services
        },
        var.defaults.karpenter_nodepools.gpu.enabled ? {
          ec2nodeclass-gpu = local.karpenter_ec2nodeclass_gpu
          nodepool-gpu     = local.karpenter_nodepool_gpu
        } : {},
      )
    }
  }

  builtin_prometheus_operator_crds = {
    namespace            = { name = "monitoring", create = false }
    service_account      = null
    irsa                 = { enabled = false, role_name = null, policy_statements = [] }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.prometheus_operator_crds.repository
      chart            = var.defaults.prometheus_operator_crds.chart
      version          = var.defaults.prometheus_operator_crds.version
      crd_chart        = true
      atomic           = false
      create_namespace = false
      wait             = true
      timeout          = 300
      values           = ""
      set              = {}
    }
  }

  builtin_metrics_server = {
    namespace            = { name = "kube-system", create = false }
    service_account      = null
    irsa                 = { enabled = false, role_name = null, policy_statements = [] }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.metrics_server.repository
      chart            = var.defaults.metrics_server.chart
      version          = var.defaults.metrics_server.version
      crd_chart        = false
      atomic           = true
      create_namespace = false
      wait             = true
      timeout          = 300
      values           = ""
      set              = {}
    }
  }

  builtin_karpenter = {
    namespace            = { name = "karpenter", create = false }
    service_account      = { create = false, name = "karpenter", labels = {}, annotations = {} }
    irsa                 = { enabled = false, role_name = null, policy_statements = [] }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.karpenter.repository
      chart            = var.defaults.karpenter.chart
      version          = var.defaults.karpenter.version
      crd_chart        = false
      atomic           = true
      create_namespace = false
      wait             = true
      timeout          = 300
      set              = {}
      values           = ""
    }
  }

  builtin_k8s_monitoring = {
    namespace            = { name = "monitoring", create = false }
    service_account      = null
    irsa                 = { enabled = false, role_name = null, policy_statements = [] }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.k8s_monitoring.repository
      chart            = var.defaults.k8s_monitoring.chart
      version          = var.defaults.k8s_monitoring.version
      crd_chart        = false
      atomic           = true
      create_namespace = false
      wait             = true
      timeout          = 300
      set              = {}
      values           = ""
    }
  }

  builtin_prometheus_rds_exporter = {
    namespace       = { name = "monitoring", create = false }
    service_account = { create = true, name = "prometheus-rds-exporter", labels = {}, annotations = {} }
    irsa = {
      enabled   = true
      role_name = null
      policy_statements = [
        { sid = "", effect = "Allow", actions = ["tag:GetResources"], resources = ["*"] },
        { sid = "", effect = "Allow", actions = ["rds:DescribeDBInstances", "rds:DescribeDBLogFiles"], resources = ["arn:aws:rds:*:*:db:*"] },
        { sid = "", effect = "Allow", actions = ["rds:DescribeDBClusters"], resources = ["arn:aws:rds:*:*:cluster:*"] },
        { sid = "", effect = "Allow", actions = ["rds:DescribePendingMaintenanceActions"], resources = ["*"] },
        { sid = "", effect = "Allow", actions = ["rds:DescribeAccountAttributes"], resources = ["*"] },
        { sid = "", effect = "Allow", actions = ["rds:DescribeDBMajorEngineVersions"], resources = ["*"] },
        { sid = "", effect = "Allow", actions = ["cloudwatch:GetMetricData"], resources = ["*"] },
        { sid = "", effect = "Allow", actions = ["servicequotas:GetServiceQuota"], resources = ["*"] },
        { sid = "", effect = "Allow", actions = ["ec2:DescribeInstanceTypes"], resources = ["*"] },
      ]
    }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.prometheus_rds_exporter.repository
      chart            = var.defaults.prometheus_rds_exporter.chart
      version          = var.defaults.prometheus_rds_exporter.version
      crd_chart        = false
      atomic           = true
      create_namespace = false
      wait             = true
      timeout          = 300
      set              = {}
      values           = ""
    }
  }

  builtin_coprocessor_sql_exporter = {
    namespace            = { name = "monitoring", create = false }
    service_account      = null
    irsa                 = { enabled = false, role_name = null, policy_statements = [] }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.coprocessor_sql_exporter.repository
      chart            = var.defaults.coprocessor_sql_exporter.chart
      version          = var.defaults.coprocessor_sql_exporter.version
      crd_chart        = false
      atomic           = true
      create_namespace = false
      wait             = true
      timeout          = 300
      set              = {}
      values           = ""
    }
  }

  builtin_prometheus_postgres_exporter = {
    namespace            = { name = "monitoring", create = false }
    service_account      = null
    irsa                 = { enabled = false, role_name = null, policy_statements = [] }
    additional_manifests = { enabled = false, manifests = {} }
    helm_chart = {
      enabled          = true
      repository       = var.defaults.prometheus_postgres_exporter.repository
      chart            = var.defaults.prometheus_postgres_exporter.chart
      version          = var.defaults.prometheus_postgres_exporter.version
      crd_chart        = false
      atomic           = true
      create_namespace = false
      wait             = true
      timeout          = 300
      set              = {}
      values           = ""
    }
  }

  # ── Merged applications map ──────────────────────────────────────────────────
  # extra entries with the same key as a built-in override the built-in entirely.
  applications = merge(
    var.defaults.karpenter_nodepools.enabled ? { karpenter-nodepools = local.builtin_karpenter_nodepools } : {},
    var.defaults.prometheus_operator_crds.enabled ? { prometheus-operator-crds = local.builtin_prometheus_operator_crds } : {},
    var.defaults.metrics_server.enabled ? { metrics-server = local.builtin_metrics_server } : {},
    var.defaults.karpenter.enabled ? { karpenter = local.builtin_karpenter } : {},
    var.defaults.k8s_monitoring.enabled ? { k8s-monitoring = local.builtin_k8s_monitoring } : {},
    var.defaults.prometheus_rds_exporter.enabled ? { prometheus-rds-exporter = local.builtin_prometheus_rds_exporter } : {},
    var.defaults.prometheus_postgres_exporter.enabled ? { prometheus-postgres-exporter = local.builtin_prometheus_postgres_exporter } : {},
    var.defaults.coprocessor_sql_exporter.enabled ? { coprocessor-sql-exporter = local.builtin_coprocessor_sql_exporter } : {},
    var.extra,
  )

  namespace_apps = {
    for key, app in local.applications : key => app
    if app.namespace.create
  }

  service_account_apps = {
    for key, app in local.applications : key => app
    if app.service_account != null && app.service_account.create
  }

  irsa_apps = {
    for key, app in local.applications : key => app
    if app.irsa.enabled
  }

  helm_apps = {
    for key, app in local.applications : key => app
    if app.helm_chart != null && app.helm_chart.enabled
  }

  # Per-chart ordered list of YAML fragments passed to Helm as separate values
  # files. Helm deep-merges them in order (later entries win on conflicts), which
  # avoids the duplicate-key last-wins pitfall of concatenating them into one
  # YAML string. Built-in base values come first; user-supplied tfvars values
  # come last so they always take precedence.
  #
  # Extra (non-builtin) charts fall back to their single app.helm_chart.values
  # string via the lookup default.
  helm_value_fragments = {
    "metrics-server" = compact([
      local.metrics_server_base_values,
      var.defaults.metrics_server.values,
    ])
    "karpenter" = compact([
      local.karpenter_base_values,
      var.defaults.karpenter.values,
    ])
    "k8s-monitoring" = compact([
      local.k8s_monitoring_base_values,
      var.defaults.k8s_monitoring.values,
    ])
    "prometheus-rds-exporter" = compact([
      local.prometheus_rds_exporter_base_values,
      var.defaults.prometheus_rds_exporter.values,
    ])
    "prometheus-postgres-exporter" = compact([
      local.prometheus_postgres_exporter_base_values,
      var.defaults.prometheus_postgres_exporter.values,
    ])
    "coprocessor-sql-exporter" = compact([
      local.coprocessor_sql_exporter_base_values,
      var.defaults.coprocessor_sql_exporter.values,
    ])
  }

  # Substitute standard placeholders in each fragment and return a list(string)
  # ready to pass directly to helm_release.values.
  #
  # Supported placeholders:
  #   __partner__ → var.partner_name
  #   __network__ → var.environment
  resolved_helm_values = {
    for key, app in local.helm_apps : key => [
      for v in lookup(local.helm_value_fragments, key, compact([app.helm_chart.values])) :
      replace(replace(v, "__partner__", var.partner_name), "__network__", var.environment)
      if trimspace(v) != ""
    ]
  }

  # CRD-only releases are deployed first; all other releases depend on them.
  crd_helm_apps = {
    for key, app in local.helm_apps : key => app
    if app.helm_chart.crd_chart
  }

  app_helm_apps = {
    for key, app in local.helm_apps : key => app
    if !app.helm_chart.crd_chart
  }

  manifests_apps = {
    for key, app in local.applications : key => app
    if app.additional_manifests.enabled
  }

  # IRSA role ARN annotation, keyed by app name. Merged into SA annotations automatically.
  irsa_role_annotations = {
    for key, role in aws_iam_role.irsa :
    key => { "eks.amazonaws.com/role-arn" = role.arn }
  }
}

# ***************************************
#  Namespaces
# ***************************************
resource "kubernetes_namespace" "this" {
  for_each = local.namespace_apps

  metadata {
    name = each.value.namespace.name
  }
}

# ***************************************
#  Service Accounts
# ***************************************
resource "kubernetes_service_account" "this" {
  for_each = local.service_account_apps

  metadata {
    name      = each.value.service_account.name
    namespace = each.value.namespace.name
    labels    = each.value.service_account.labels
    annotations = merge(
      each.value.service_account.annotations,
      lookup(local.irsa_role_annotations, each.key, {}),
    )
  }

  depends_on = [kubernetes_namespace.this, aws_iam_role_policy_attachment.irsa]
}

# ***************************************
#  IRSA
# ***************************************
data "aws_iam_policy_document" "irsa_assume_role" {
  for_each = local.irsa_apps

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:sub"
      values   = ["system:serviceaccount:${each.value.namespace.name}:${try(each.value.service_account.name, each.key)}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.oidc_provider_id}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "irsa" {
  for_each = local.irsa_apps

  dynamic "statement" {
    for_each = each.value.irsa.policy_statements
    iterator = stmt

    content {
      sid       = stmt.value.sid
      effect    = stmt.value.effect
      actions   = stmt.value.actions
      resources = stmt.value.resources
    }
  }
}

resource "aws_iam_role" "irsa" {
  for_each = local.irsa_apps

  name               = coalesce(each.value.irsa.role_name, "${each.key}-${var.partner_name}-${var.environment}")
  assume_role_policy = data.aws_iam_policy_document.irsa_assume_role[each.key].json
}

resource "aws_iam_policy" "irsa" {
  for_each = local.irsa_apps

  name   = coalesce(each.value.irsa.role_name, "${each.key}-${var.partner_name}-${var.environment}")
  policy = data.aws_iam_policy_document.irsa[each.key].json
}

resource "aws_iam_role_policy_attachment" "irsa" {
  for_each = local.irsa_apps

  role       = aws_iam_role.irsa[each.key].name
  policy_arn = aws_iam_policy.irsa[each.key].arn
}

# ***************************************
#  Helm Releases — CRDs first
# ***************************************
resource "helm_release" "crds" {
  for_each = local.crd_helm_apps

  name             = each.key
  repository       = each.value.helm_chart.repository
  chart            = each.value.helm_chart.chart
  version          = each.value.helm_chart.version
  namespace        = each.value.namespace.name
  create_namespace = each.value.helm_chart.create_namespace
  atomic           = each.value.helm_chart.atomic
  wait             = each.value.helm_chart.wait
  timeout          = each.value.helm_chart.timeout

  values = local.resolved_helm_values[each.key]

  set = [for key, value in merge(
    each.value.helm_chart.set,
    lookup(var.set_computed, each.key, {}),
  ) : { name = key, value = value }]

  depends_on = [kubernetes_namespace.this, kubernetes_service_account.this, aws_iam_role_policy_attachment.irsa]
}

# ***************************************
#  Helm Releases — Applications
# ***************************************
resource "helm_release" "apps" {
  for_each = local.app_helm_apps

  name             = each.key
  repository       = each.value.helm_chart.repository
  chart            = each.value.helm_chart.chart
  version          = each.value.helm_chart.version
  namespace        = each.value.namespace.name
  create_namespace = each.value.helm_chart.create_namespace
  atomic           = each.value.helm_chart.atomic
  wait             = each.value.helm_chart.wait
  timeout          = each.value.helm_chart.timeout

  values = local.resolved_helm_values[each.key]

  set = [for key, value in merge(
    each.value.helm_chart.set,
    lookup(var.set_computed, each.key, {}),
  ) : { name = key, value = value }]

  depends_on = [kubernetes_namespace.this, kubernetes_service_account.this, aws_iam_role_policy_attachment.irsa, helm_release.crds]
}

# ***************************************
#  Additional Manifests
# ***************************************
resource "kubernetes_manifest" "additional" {
  for_each = merge([
    for app_key, app in local.manifests_apps : {
      for name, yaml in app.additional_manifests.manifests :
      "${app_key}/${name}" => yamldecode(
        replace(
          replace(
            replace(yaml, "__region__", var.manifests_vars.region),
            "__cluster_name__", var.manifests_vars.cluster_name
          ),
          "__node_role__", var.manifests_vars.node_role
        )
      )
    }
  ]...)

  manifest   = each.value
  depends_on = [helm_release.crds, helm_release.apps]
}
