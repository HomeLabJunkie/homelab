locals {
  # K3s shares metrics across components; keep the copies used by the dashboards.
  control_plane_service_monitors = {
    for component, patterns in {
      apiserver = [
        "(container|kubelet|scheduler)_.+",
        "apiserver_(request_body_size_bytes|response_sizes|watch_events_sizes)_.+",
        "apiserver_watch_(list_duration_seconds|cache_read_wait_seconds)_.+",
      ]
      controller_manager = ["(apiserver|etcd|kubelet|container|scheduler)_.+"]
      scheduler          = ["(apiserver|etcd|kubelet|container|workqueue)_.+"]
      kubelet            = ["(apiserver|etcd|scheduler|workqueue|container)_.+"]
      } : component => {
      metricRelabelings = [{
        action       = "drop"
        sourceLabels = ["__name__"]
        regex        = join("|", patterns)
      }]
    }
  }
}

resource "kubernetes_manifest" "monitoring_system" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "monitoring-system"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/prometheus-community/charts"
        chart          = "kube-prometheus-stack"
        targetRevision = "96.3.0"
        helm = {
          releaseName = "monitoring-system"
          values = yamlencode({
            alertmanager = {
              alertmanagerSpec = {
                secrets = ["ntfy-auth"]
                # TODO: Revisit resource sizing after measuring usage.
                resources = { requests = { cpu = "10m", memory = "64Mi" } }
              }
              config = {
                receivers = [{
                  name = "ntfy"
                  webhook_configs = [{
                    url = "http://ntfy.monitoring-system/alerts?template=alertmanager"
                    # A big group (18 node alerts on 2026-12-06) still exceeds ntfy's
                    # message size; the payload's truncatedAlerts counts the rest
                    max_alerts = 5
                    http_config = {
                      authorization = { credentials_file = "/etc/alertmanager/secrets/ntfy-auth/token" }
                    }
                  }]
                  }, {
                  name = "ntfy-watchdog"
                  webhook_configs = [{
                    url           = "http://ntfy.monitoring-system/"
                    send_resolved = false
                    http_config = {
                      authorization = { credentials_file = "/etc/alertmanager/secrets/ntfy-auth/token" }
                    }
                    payload = jsonencode({
                      topic       = "alerts"
                      title       = "Monitoring heartbeat missing"
                      message     = "Watchdog heartbeats stopped for ${var.domain}"
                      delay       = "15m"
                      sequence_id = "watchdog"
                    })
                  }]
                  }, {
                  name = "null"
                }]
                route = {
                  # Per alert name, so one noisy namespace can't exceed ntfy's message size
                  group_by        = ["namespace", "alertname"]
                  group_interval  = "5m"
                  group_wait      = "30s"
                  receiver        = "ntfy"
                  repeat_interval = "12h"
                  routes = [{
                    matchers        = ["alertname = Watchdog"]
                    receiver        = "ntfy-watchdog"
                    group_wait      = "0s"
                    group_interval  = "1m"
                    repeat_interval = "5m"
                    }, {
                    # Rook's straight-line forecast over every node filesystem; one kernel
                    # update on /boot reads as "full in 5 days". NodeFilesystemSpaceFillingUp
                    # and NodeFilesystemAlmostOutOfSpace cover real low-disk cases.
                    matchers = ["alertname = CephNodeDiskspaceWarning"]
                    receiver = "null"
                  }]
                }
              }
            }
            grafana = {
              enabled                = false
              forceDeployDashboards  = true
              forceDeployDatasources = true
              additionalDataSources = [{
                name = "Loki"
                type = "loki"
                url  = "http://loki.loki:3100"
              }]
            }
            prometheusOperator = {
              # TODO: Revisit resource sizing after measuring usage.
              resources                = { requests = { cpu = "10m", memory = "64Mi" } }
              prometheusConfigReloader = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
              admissionWebhooks = {
                patch = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
              }
            }
            kube-state-metrics       = { resources = { requests = { cpu = "10m", memory = "32Mi" } } }
            prometheus-node-exporter = {
              resources = { requests = { cpu = "10m", memory = "32Mi" } }
              # Collectors that are off by default, for the Node Exporter Full dashboard
              extraArgs = [
                "--collector.systemd",
                "--collector.systemd.unit-include=.+\\.(service|timer|socket)",
                "--collector.processes",
                "--collector.tcpstat",
                "--collector.interrupts",
              ]
              # The systemd collector talks to systemd over the host's D-Bus socket
              extraHostVolumeMounts = [{
                name      = "dbus"
                hostPath  = "/run/dbus/system_bus_socket"
                type      = "Socket"
                mountPath = "/var/run/dbus/system_bus_socket"
                readOnly  = true
              }]
            }
            # Only Linux nodes here: skip the AIX and macOS node-exporter dashboards
            nodeExporter  = { operatingSystems = { aix = { enabled = false }, darwin = { enabled = false } } }
            kubeEtcd      = { endpoints = var.control_plane_ips }
            kubeApiServer = { serviceMonitor = local.control_plane_service_monitors.apiserver }
            kubeControllerManager = {
              endpoints      = var.control_plane_ips
              serviceMonitor = local.control_plane_service_monitors.controller_manager
            }
            kubeScheduler = {
              endpoints      = var.control_plane_ips
              serviceMonitor = local.control_plane_service_monitors.scheduler
            }
            kubelet = {
              serviceMonitor = local.control_plane_service_monitors.kubelet
            }
            # K3s runs kube-proxy in-process with metrics on localhost only
            kubeProxy = { enabled = false }
            prometheus = {
              additionalPodMonitors = [{
                name              = "ztunnel"
                namespaceSelector = { matchNames = ["istio-system"] }
                selector          = { matchLabels = { app = "ztunnel" } }
                podTargetLabels   = ["app"]
                podMetricsEndpoints = [{
                  port = "ztunnel-stats"
                  path = "/stats/prometheus"
                }]
              }]
              additionalServiceMonitors = [{
                name              = "istiod"
                namespaceSelector = { matchNames = ["istio-system"] }
                selector          = { matchLabels = { app = "istiod" } }
                # The Istio Control Plane dashboard filters its Go runtime panels on app="istiod"
                podTargetLabels = ["app"]
                endpoints       = [{ port = "http-monitoring" }]
                }, {
                # Argo CD installs before the monitoring stack, so its chart can't
                # create ServiceMonitors; its metrics Services are scraped from here
                name              = "argocd"
                namespaceSelector = { matchNames = ["argocd"] }
                selector = {
                  matchExpressions = [{
                    key      = "app.kubernetes.io/name"
                    operator = "In"
                    values   = ["argocd-metrics", "argocd-server-metrics", "argocd-repo-server-metrics"]
                  }]
                }
                endpoints = [{
                  port = "http-metrics"
                  # The ArgoCD dashboard (14584) expects the upstream job names; ours default
                  # to the Service names
                  relabelings = [{
                    sourceLabels = ["job"]
                    regex        = "argocd-application-controller-metrics"
                    targetLabel  = "job"
                    replacement  = "argocd-metrics"
                    }, {
                    sourceLabels = ["job"]
                    regex        = "argocd-repo-server-metrics"
                    targetLabel  = "job"
                    replacement  = "argocd-repo-server"
                  }]
                }]
              }]
              prometheusSpec = {
                ruleSelectorNilUsesHelmValues           = false
                serviceMonitorSelectorNilUsesHelmValues = false
                resources = {
                  limits   = { memory = "3Gi" }
                  requests = { cpu = "100m", memory = "2Gi" }
                }
                scrapeInterval = "60s"
                containers = [{
                  name = "prometheus"
                  env  = [{ name = "GOMEMLIMIT", value = "2560MiB" }]
                }]
                # 15 days of history for the dashboards; the size cap keeps it inside the
                # volume. monitoring-system is not in Velero backups, so this stays on Ceph
                # (grow the existing PVC by hand when changing the size; the operator won't)
                retention     = "15d"
                retentionSize = "35GB"
                storageSpec = {
                  volumeClaimTemplate = {
                    spec = {
                      accessModes = ["ReadWriteOnce"]
                      resources = {
                        requests = {
                          storage = "40Gi"
                        }
                      }
                    }
                  }
                }
                podMonitorSelectorNilUsesHelmValues = false
                probeSelectorNilUsesHelmValues      = false
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "monitoring-system" }
      ignoreDifferences = local.ignore_differences
      syncPolicy = merge(local.sync_policy, {
        automated = {
          enabled  = true
          prune    = true
          selfHeal = true
        }
      })
    }
  }
  lifecycle {
    prevent_destroy = true
  }
}
