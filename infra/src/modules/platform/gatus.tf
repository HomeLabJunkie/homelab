# Gatus: uptime checks every few minutes, with a dashboard at uptime.<domain>.
# It runs here (outside the mesh, next to ntfy) so it can publish straight to the
# alerts topic with the Alertmanager token; the twice-daily status report is the
# deep check, this is the fast "is it up" one.
locals {
  gatus_http_conditions = [
    "[STATUS] < 400",
    "[CERTIFICATE_EXPIRATION] > 168h", # Let's Encrypt renews at 30 days left
  ]
  gatus_alerts = [{ type = "ntfy" }]

  gatus_endpoints = concat(
    [for name, host in {
      SSO       = "auth"
      ArgoCD    = "argocd"
      Forgejo   = "git"
      Grafana   = "grafana"
      Home      = "home"
      ntfy      = "ntfy"
      Paperless = "paperless"
      } : {
      name       = name
      group      = "Cluster"
      url        = "https://${host}.${var.domain}/"
      conditions = local.gatus_http_conditions
      alerts     = local.gatus_alerts
    }],
    # Apps an environment may leave out (var.excluded_apps)
    [for app, check in {
      immich      = { name = "Photos", host = "photos" }
      vaultwarden = { name = "Passwords", host = "vaultwarden" }
      website     = { name = "Website", host = "www" }
      } : {
      name       = check.name
      group      = "Cluster"
      url        = "https://${check.host}.${var.domain}/"
      conditions = local.gatus_http_conditions
      alerts     = local.gatus_alerts
    } if !contains(var.excluded_apps, app)],
    [for domain in var.extra_domains : {
      name       = domain
      group      = "Cluster"
      url        = "https://${domain}/"
      conditions = local.gatus_http_conditions
      alerts     = local.gatus_alerts
    }],
    # Sites on unraid behind its own reverse proxy (LAN requests skip its login)
    [for host in ["auth", "grafana", "ha", "ninja", "npm", "phpmyadmin", "rackpeek", "unraid"] : {
      name  = host
      group = "unraid"
      url   = "https://${host}.homelabjunkie.com/"
      # Home Assistant's proxy host asks the cluster to sign in: a 401 still shows
      # the proxy and its login layer answering
      conditions = host == "ha" ? ["[STATUS] == any(200, 302, 401)", local.gatus_http_conditions[1]] : local.gatus_http_conditions
      alerts     = local.gatus_alerts
    }],
    [
      {
        name       = "Router UI"
        group      = "Network"
        url        = "https://192.168.1.3:8443/"
        client     = { insecure = true } # self-signed
        conditions = ["[STATUS] < 400"]
        alerts     = local.gatus_alerts
      },
      {
        # Tailnet control server + DERP relay on the Pi 5 (homelab-config headscale/)
        name       = "headscale"
        group      = "Network"
        url        = "https://hs.jeffriffle.com/health"
        conditions = local.gatus_http_conditions
        alerts     = local.gatus_alerts
      },
      {
        name       = "LAN DNS"
        group      = "Network"
        url        = "192.168.1.3"
        dns        = { query-name = var.domain, query-type = "A" }
        conditions = ["[DNS_RCODE] == NOERROR"]
        alerts     = local.gatus_alerts
      },
      {
        name       = "Internet DNS"
        group      = "Network"
        url        = "1.1.1.1"
        dns        = { query-name = var.domain, query-type = "A" }
        conditions = ["[DNS_RCODE] == NOERROR"]
        alerts     = local.gatus_alerts
      },
    ],
  )
}

resource "kubernetes_manifest" "gatus" {
  depends_on = [kubernetes_manifest.openbao_resources]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "gatus"
      namespace   = "argocd"
      annotations = { "argocd.argoproj.io/compare-options" = "IncludeMutationWebhook=true" }
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bjw-s-labs/helm"
        chart          = "app-template"
        targetRevision = "5.5.2"
        helm = {
          releaseName = "gatus"
          values = yamlencode({
            controllers = {
              main = {
                strategy = "Recreate" # SQLite on a ReadWriteOnce volume
                containers = {
                  main = {
                    image = { repository = "docker.io/twinproduction/gatus", tag = "v5.38.0" }
                    env = {
                      GATUS_CONFIG_PATH = "/config/config.yaml"
                      TZ                = "America/Chicago"
                    }
                    envFrom = [{ secretRef = { name = "gatus-ntfy" } }]
                    resources = {
                      requests = { cpu = "10m", memory = "32Mi" }
                      limits   = { memory = "128Mi" }
                    }
                    probes = {
                      liveness  = { enabled = true, custom = true, spec = { httpGet = { path = "/health", port = 8080 } } }
                      readiness = { enabled = true, custom = true, spec = { httpGet = { path = "/health", port = 8080 } } }
                    }
                    securityContext = {
                      allowPrivilegeEscalation = false
                      readOnlyRootFilesystem   = true
                      capabilities             = { drop = ["ALL"] }
                    }
                  }
                }
              }
            }
            defaultPodOptions = {
              securityContext = {
                runAsNonRoot        = true
                runAsUser           = 65534
                runAsGroup          = 65534
                fsGroup             = 65534
                fsGroupChangePolicy = "OnRootMismatch"
                seccompProfile      = { type = "RuntimeDefault" }
              }
            }
            service = { main = { controller = "main", ports = { http = { port = 8080 } } } }
            serviceMonitor = {
              main = {
                service   = { identifier = "main" }
                endpoints = [{ port = "http", path = "/metrics", interval = "1m" }]
              }
            }
            route = {
              main = {
                parentRefs = [{ name = "gateway", namespace = "istio-system", sectionName = "https" }]
                hostnames  = ["uptime.${var.domain}"]
                rules      = [{ backendRefs = [{ identifier = "main", port = 8080 }] }]
              }
            }
            persistence = {
              data = {
                accessMode   = "ReadWriteOnce"
                size         = "1Gi"
                globalMounts = [{ path = "/data" }]
              }
              config = {
                type         = "configMap"
                identifier   = "config"
                globalMounts = [{ path = "/config", readOnly = true }]
              }
            }
            configMaps = {
              config = {
                data = {
                  "config.yaml" = yamlencode({
                    metrics = true
                    storage = { type = "sqlite", path = "/data/data.db" }
                    ui      = { title = "Uptime", header = "Uptime" }
                    alerting = {
                      ntfy = {
                        url   = "http://ntfy.monitoring-system"
                        topic = "alerts"
                        # Gatus fills this in from its NTFY_TOKEN environment variable
                        token    = "$${NTFY_TOKEN}"
                        click    = "https://uptime.${var.domain}"
                        priority = 4
                        default-alert = {
                          failure-threshold = 3
                          success-threshold = 2
                          send-on-resolved  = true
                        }
                      }
                    }
                    endpoints = [for endpoint in local.gatus_endpoints : merge({ interval = "2m" }, endpoint)]
                  })
                }
              }
            }
            secrets = {
              ntfy = {
                forceRename = "gatus-ntfy"
                annotations = { "argocd.argoproj.io/sync-wave" = "-1" }
                stringData = {
                  # The token Alertmanager publishes with (same namespace, same topic)
                  NTFY_TOKEN = "bao:secret/data/monitoring-system/ntfy#token"
                }
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "monitoring-system" }
      ignoreDifferences = local.ignore_differences
      syncPolicy = merge(local.sync_policy, {
        automated = {
          enabled  = !var.recovery_mode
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
