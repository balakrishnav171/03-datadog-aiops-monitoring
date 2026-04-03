resource "datadog_dashboard" "sre_overview" {
  title        = "SRE Golden Signals — ${var.environment}"
  description  = "SRE four golden signals: Latency, Traffic, Errors, Saturation"
  layout_type  = "ordered"
  is_read_only = false

  widget {
    group_definition {
      title            = "🚦 Latency"
      layout_type      = "ordered"
      background_color = "blue"

      widget {
        timeseries_definition {
          title = "Request Latency P50/P95/P99"
          request {
            q            = "p50:trace.web.request{env:${var.environment}}"
            display_type = "line"
            style {
              palette    = "dog_classic"
              line_type  = "solid"
              line_width = "normal"
            }
          }
          request {
            q            = "p95:trace.web.request{env:${var.environment}}"
            display_type = "line"
          }
          request {
            q            = "p99:trace.web.request{env:${var.environment}}"
            display_type = "line"
          }
          yaxis {
            include_zero = true
            min          = "0"
          }
        }
      }
    }
  }

  widget {
    group_definition {
      title            = "📈 Traffic"
      layout_type      = "ordered"
      background_color = "green"

      widget {
        timeseries_definition {
          title = "Requests Per Second"
          request {
            q            = "sum:trace.web.request.hits{env:${var.environment}}.as_rate()"
            display_type = "bars"
          }
        }
      }
    }
  }

  widget {
    group_definition {
      title            = "🔴 Errors"
      layout_type      = "ordered"
      background_color = "red"

      widget {
        timeseries_definition {
          title = "Error Rate (%)"
          request {
            q            = "sum:trace.web.request.errors{env:${var.environment}}.as_rate() / sum:trace.web.request.hits{env:${var.environment}}.as_rate() * 100"
            display_type = "line"
          }
        }
      }
    }
  }

  widget {
    group_definition {
      title            = "⚡ Saturation"
      layout_type      = "ordered"
      background_color = "yellow"

      widget {
        timeseries_definition {
          title = "CPU Utilization by Node"
          request {
            q            = "avg:kubernetes.cpu.usage.total{env:${var.environment}} by {host} / avg:kubernetes.cpu.capacity{env:${var.environment}} by {host} * 100"
            display_type = "line"
          }
        }
      }

      widget {
        timeseries_definition {
          title = "Memory Utilization by Node"
          request {
            q            = "avg:kubernetes.memory.usage{env:${var.environment}} by {host} / avg:kubernetes.memory.capacity{env:${var.environment}} by {host} * 100"
            display_type = "line"
          }
        }
      }
    }
  }

  widget {
    alert_graph_definition {
      alert_id = datadog_monitor.node_cpu_high.id
      viz_type = "timeseries"
      title    = "Node CPU Alert Status"
    }
  }

  tags = local.tags
}
