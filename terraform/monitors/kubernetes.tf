terraform {
  required_providers {
    datadog = { source = "DataDog/datadog", version = "~> 3.39" }
  }
}

variable "environment"       { type = string; default = "production" }
variable "notification_slack"{ type = string; default = "@slack-sre-alerts" }
variable "notification_pager"{ type = string; default = "@pagerduty-sre" }

locals {
  tags = ["env:${var.environment}", "team:sre", "managed_by:terraform"]
  notify_high     = "${var.notification_slack} ${var.notification_pager}"
  notify_medium   = var.notification_slack
}

resource "datadog_monitor" "crashloopbackoff" {
  name    = "[K8s] CrashLoopBackOff — ${var.environment}"
  type    = "metric alert"
  query   = "sum(last_5m):sum:kubernetes.containers.restarts{env:${var.environment}} by {pod_name,kube_namespace} > 5"
  message = "Pod {{pod_name.name}} in {{kube_namespace.name}} is CrashLoopBackOff (restarts > 5 in 5min)\n\nRunbook: https://runbooks.example.com/crashloopbackoff\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 5
    warning  = 3
  }
  notify_no_data    = false
  renotify_interval = 30
  tags              = concat(local.tags, ["alert_type:crashloop"])
}

resource "datadog_monitor" "oomkilled" {
  name    = "[K8s] OOMKilled — ${var.environment}"
  type    = "event alert"
  query   = "events('sources:kubernetes priority:all tags:reason:OOMKilling').rollup('count').last('5m') > 0"
  message = "OOMKilled event detected in Kubernetes cluster.\n\nRunbook: https://runbooks.example.com/pod-oom-killed\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 0
  }
  tags = concat(local.tags, ["alert_type:oomkill"])
}

resource "datadog_monitor" "deployment_replicas" {
  name    = "[K8s] Deployment Available Replicas < Desired — ${var.environment}"
  type    = "metric alert"
  query   = "min(last_5m):sum:kubernetes_state.deployment.replicas_available{env:${var.environment}} by {deployment,kube_namespace} / sum:kubernetes_state.deployment.replicas_desired{env:${var.environment}} by {deployment,kube_namespace} < 0.8"
  message = "Deployment {{deployment.name}} in {{kube_namespace.name}} has < 80% available replicas.\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 0.8
    warning  = 0.9
  }
  tags = concat(local.tags, ["alert_type:deployment"])
}

resource "datadog_monitor" "daemonset_unavailable" {
  name    = "[K8s] DaemonSet Pods Unavailable — ${var.environment}"
  type    = "metric alert"
  query   = "max(last_5m):sum:kubernetes_state.daemonset.pods_unavailable{env:${var.environment}} by {daemonset,kube_namespace} > 0"
  message = "DaemonSet {{daemonset.name}} has unavailable pods.\n\n${local.notify_medium}"
  monitor_thresholds {
    critical = 0
  }
  tags = concat(local.tags, ["alert_type:daemonset"])
}

resource "datadog_monitor" "node_not_ready" {
  name    = "[K8s] Node NotReady — ${var.environment}"
  type    = "metric alert"
  query   = "max(last_5m):sum:kubernetes_state.node.status{status:schedulable,env:${var.environment}} by {node} < 1"
  message = "Kubernetes node {{node.name}} is NotReady!\n\nRunbook: https://runbooks.example.com/node-not-ready\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 1
  }
  tags = concat(local.tags, ["alert_type:node"])
}

resource "datadog_monitor" "node_cpu_high" {
  name    = "[K8s] Node CPU > 90% — ${var.environment}"
  type    = "metric alert"
  query   = "avg(last_15m):avg:kubernetes.cpu.usage.total{env:${var.environment}} by {host} / avg:kubernetes.cpu.capacity{env:${var.environment}} by {host} * 100 > 90"
  message = "Node {{host.name}} CPU > 90%.\n\n${local.notify_medium}"
  monitor_thresholds {
    critical = 90
    warning  = 80
  }
  tags = concat(local.tags, ["alert_type:node-cpu"])
}

resource "datadog_monitor" "node_memory_high" {
  name    = "[K8s] Node Memory > 90% — ${var.environment}"
  type    = "metric alert"
  query   = "avg(last_15m):avg:kubernetes.memory.usage{env:${var.environment}} by {host} / avg:kubernetes.memory.capacity{env:${var.environment}} by {host} * 100 > 90"
  message = "Node {{host.name}} memory > 90%.\n\n${local.notify_medium}"
  monitor_thresholds {
    critical = 90
    warning  = 85
  }
  tags = concat(local.tags, ["alert_type:node-memory"])
}

resource "datadog_monitor" "node_disk_high" {
  name    = "[K8s] Node Disk > 85% — ${var.environment}"
  type    = "metric alert"
  query   = "avg(last_10m):avg:kubernetes.filesystem.usage{env:${var.environment}} by {host} / avg:kubernetes.filesystem.capacity{env:${var.environment}} by {host} * 100 > 85"
  message = "Node {{host.name}} disk usage > 85%. Clean up or expand storage.\n\n${local.notify_medium}"
  monitor_thresholds {
    critical = 85
    warning  = 75
  }
  tags = concat(local.tags, ["alert_type:node-disk"])
}

resource "datadog_monitor" "pod_cpu_throttling" {
  name    = "[K8s] Pod CPU Throttling > 50% — ${var.environment}"
  type    = "metric alert"
  query   = "avg(last_10m):avg:kubernetes.cpu.cfs.throttled.seconds.total{env:${var.environment}} by {pod_name,kube_namespace} / avg:kubernetes.cpu.cfs.periods.total{env:${var.environment}} by {pod_name,kube_namespace} * 100 > 50"
  message = "Pod {{pod_name.name}} is CPU-throttled > 50%. Consider increasing CPU limits.\n\n${local.notify_medium}"
  monitor_thresholds {
    critical = 50
    warning  = 30
  }
  tags = concat(local.tags, ["alert_type:cpu-throttle"])
}

resource "datadog_monitor" "pvc_pending" {
  name    = "[K8s] PVC Pending > 5min — ${var.environment}"
  type    = "metric alert"
  query   = "max(last_5m):sum:kubernetes_state.persistentvolumeclaim.status{phase:pending,env:${var.environment}} by {persistentvolumeclaim,kube_namespace} > 0"
  message = "PVC {{persistentvolumeclaim.name}} has been Pending for > 5 minutes.\n\nRunbook: https://runbooks.example.com/pvc-pending\n\n${local.notify_medium}"
  monitor_thresholds {
    critical = 0
  }
  tags = concat(local.tags, ["alert_type:pvc"])
}

resource "datadog_monitor" "api_server_latency" {
  name    = "[K8s] API Server P99 Latency > 1s — ${var.environment}"
  type    = "metric alert"
  query   = "p99(last_10m):histogram_quantile(0.99, sum:apiserver_request_duration_seconds_bucket{env:${var.environment}}.rollup(rate, 60)) > 1"
  message = "Kubernetes API server P99 latency > 1 second.\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 1
    warning  = 0.5
  }
  tags = concat(local.tags, ["alert_type:apiserver"])
}

resource "datadog_monitor" "ingress_5xx" {
  name    = "[K8s] Ingress 5xx Error Rate > 1% — ${var.environment}"
  type    = "metric alert"
  query   = "sum(last_5m):sum:nginx.net.request_per_s{status:5xx,env:${var.environment}} by {ingress,kube_namespace} / sum:nginx.net.request_per_s{env:${var.environment}} by {ingress,kube_namespace} * 100 > 1"
  message = "Ingress {{ingress.name}} 5xx error rate > 1%.\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 1
    warning  = 0.5
  }
  tags = concat(local.tags, ["alert_type:ingress"])
}

resource "datadog_monitor" "service_endpoint_zero" {
  name    = "[K8s] Service Has Zero Endpoints — ${var.environment}"
  type    = "metric alert"
  query   = "max(last_5m):sum:kubernetes_state.endpoint.address_available{env:${var.environment}} by {endpoint,kube_namespace} < 1"
  message = "Service {{endpoint.name}} has zero healthy endpoints!\n\nRunbook: https://runbooks.example.com/service-unavailable\n\n${local.notify_high}"
  monitor_thresholds {
    critical = 1
  }
  tags = concat(local.tags, ["alert_type:endpoint"])
}
