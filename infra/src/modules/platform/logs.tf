# Logs in Grafana: "Logs" and "Access logs" dashboards over Loki, and Kubernetes events kept in Loki.
# Events only live about an hour in the API server; event-exporter prints each one
# as a JSON line, which promtail ships to Loki like any other pod output.
# Query them with {app="event-exporter"} | json
resource "kubernetes_manifest" "logs" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "logs"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bjw-s-labs/helm"
        chart          = "app-template"
        targetRevision = "5.4.0"
        helm = {
          releaseName = "event-exporter"
          values = yamlencode({
            # The dashboard's Grafana and LogQL {{...}} placeholders must reach Grafana
            # as written, not be read as Helm templates
            global = {
              templateEvaluation = {
                excludePaths = [
                  ["configMaps", "dashboard", "data", "logs.json"],
                  ["configMaps", "access-dashboard", "data", "access-logs.json"],
                ]
              }
            }
            controllers = {
              event-exporter = {
                serviceAccount = { identifier = "event-exporter" }
                pod            = { automountServiceAccountToken = true } # the chart defaults to false
                containers = {
                  exporter = {
                    image = { repository = "ghcr.io/resmoio/kubernetes-event-exporter", tag = "v1.7" }
                    args  = ["-conf=/config/config.yaml"]
                    securityContext = {
                      allowPrivilegeEscalation = false
                      readOnlyRootFilesystem   = true
                      capabilities             = { drop = ["ALL"] }
                    }
                    resources = {
                      requests = { cpu = "5m", memory = "32Mi" }
                      limits   = { memory = "128Mi" }
                    }
                  }
                }
              }
            }
            defaultPodOptions = {
              securityContext = {
                runAsNonRoot   = true
                runAsUser      = 65534
                runAsGroup     = 65534
                seccompProfile = { type = "RuntimeDefault" }
              }
            }
            serviceAccount = { event-exporter = {} }
            rbac = {
              roles = {
                event-exporter = {
                  type = "ClusterRole"
                  rules = [
                    # Events, plus read access to the objects they point at so labels
                    # can be added; never Secrets
                    { apiGroups = ["", "events.k8s.io"], resources = ["events"], verbs = ["get", "list", "watch"] },
                    { apiGroups = [""], resources = ["pods", "nodes", "persistentvolumes", "persistentvolumeclaims", "services", "namespaces"], verbs = ["get"] },
                    { apiGroups = ["apps"], resources = ["deployments", "statefulsets", "daemonsets", "replicasets"], verbs = ["get"] },
                    { apiGroups = ["batch"], resources = ["jobs", "cronjobs"], verbs = ["get"] },
                    # Custom resources that raise events here
                    { apiGroups = ["argoproj.io"], resources = ["applications", "applicationsets"], verbs = ["get"] },
                    { apiGroups = ["velero.io"], resources = ["backups", "restores", "schedules", "datauploads", "datadownloads", "backuprepositories"], verbs = ["get"] },
                    { apiGroups = ["ceph.rook.io"], resources = ["cephclusters", "cephblockpools", "cephfilesystems", "cephobjectstores"], verbs = ["get"] },
                    { apiGroups = ["snapshot.storage.k8s.io"], resources = ["volumesnapshots", "volumesnapshotcontents"], verbs = ["get"] },
                    { apiGroups = ["cert-manager.io"], resources = ["certificates", "certificaterequests"], verbs = ["get"] },
                  ]
                }
              }
              bindings = {
                event-exporter = {
                  type     = "ClusterRoleBinding"
                  roleRef  = { identifier = "event-exporter" }
                  subjects = [{ identifier = "event-exporter" }]
                }
              }
            }
            configMaps = {
              config = {
                data = {
                  "config.yaml" = yamlencode({
                    logLevel           = "error"
                    logFormat          = "json"
                    maxEventAgeSeconds = 60
                    # Fewer client-side throttling notices on stdout
                    kubeQPS   = 50
                    kubeBurst = 100
                    route     = { routes = [{ match = [{ receiver = "stdout" }] }] }
                    receivers = [{ name = "stdout", stdout = { deDot = true } }]
                  })
                }
              }
              # Picked up by the Grafana sidecar (label grafana_dashboard in monitoring-system)
              dashboard = {
                labels = { grafana_dashboard = "1" }
                data   = { "logs.json" = file("${path.module}/logs/dashboard.json") }
              }
              # Gateway access logs (JSON lines from the Istio gateways, see istio.tf)
              access-dashboard = {
                labels = { grafana_dashboard = "1" }
                data   = { "access-logs.json" = file("${path.module}/logs/access-dashboard.json") }
              }
            }
            persistence = {
              config = {
                type         = "configMap"
                identifier   = "config"
                globalMounts = [{ path = "/config", readOnly = true }]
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
}
