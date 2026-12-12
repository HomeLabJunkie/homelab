# Homelab status page: a health report twice a day (6:00 and 18:00 Central).
# The report CronJob reads the cluster (Kubernetes API, Argo CD, Rook Ceph, Velero and R2 usage,
# Prometheus, Alertmanager), unraid and pi5 (restricted SSH key, see status/hosts)
# and a set of HTTP probes, then writes a static page into the ConfigMap
# status-page, which nginx serves on the LAN gateway. Run it now with:
#   kubectl -n status create job --from=cronjob/status-report status-manual

# Created here rather than by Argo CD so the R2 key below can go in before the app
resource "kubernetes_namespace_v1" "status" {
  metadata {
    name = "status"
  }
}

# Read-only key for the backup bucket (from the backup stack), like Velero's own
# credentials kept out of OpenBao; the report sums the bucket for its R2 figure.
resource "kubernetes_secret_v1" "status_r2" {
  metadata {
    name      = "status-r2"
    namespace = kubernetes_namespace_v1.status.metadata[0].name
  }
  data = {
    access_key_id     = var.backup.credentials.usage.access_key_id
    secret_access_key = var.backup.credentials.usage.secret_access_key
  }
}

resource "kubernetes_manifest" "status" {
  depends_on = [kubernetes_manifest.openbao_resources, kubernetes_secret_v1.status_r2]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "status"
      namespace   = "argocd"
      annotations = { "argocd.argoproj.io/compare-options" = "IncludeMutationWebhook=true" }
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bjw-s-labs/helm"
        chart          = "app-template"
        targetRevision = "5.4.0"
        helm = {
          releaseName = "status"
          values      = yamlencode(local.status_values)
        }
      }]
      destination       = { name = "in-cluster", namespace = "status" }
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

locals {
  status_security_context = {
    allowPrivilegeEscalation = false
    readOnlyRootFilesystem   = true
    capabilities             = { drop = ["ALL"] }
  }

  status_values = {
    controllers = {
      report = {
        type = "cronjob"
        cronjob = {
          schedule                = "0 6,18 * * *"
          timeZone                = "America/Chicago"
          concurrencyPolicy       = "Forbid"
          startingDeadlineSeconds = 3600
          backoffLimit            = 1
          activeDeadlineSeconds   = 900
          ttlSecondsAfterFinished = 86400
          successfulJobsHistory   = 1
          failedJobsHistory       = 2
        }
        serviceAccount = { identifier = "report" }
        pod            = { automountServiceAccountToken = true } # the chart defaults to false
        containers = {
          main = {
            # Debian-based (not slim): has the OpenSSH client and tzdata
            image   = { repository = "docker.io/library/python", tag = "3.15-trixie" }
            command = ["python3", "-u", "/etc/status/config/report.py"]
            env = {
              HOME                    = "/tmp"
              PYTHONDONTWRITEBYTECODE = "1"
              # Every run pushes a summary to the phone (low priority when all healthy)
              NTFY_URL   = "http://ntfy.monitoring-system/alerts"
              STATUS_URL = "https://status.${var.domain}"
              # Backup bucket whose size the Backups section reports
              R2_ENDPOINT = var.backup.location.endpoint
              R2_BUCKET   = var.backup.location.bucket
            }
            securityContext = local.status_security_context
            resources = {
              requests = { cpu = "20m", memory = "32Mi" }
              limits   = { memory = "256Mi" }
            }
          }
        }
      }
      web = {
        strategy = "RollingUpdate"
        pod      = { automountServiceAccountToken = false }
        containers = {
          main = {
            image = { repository = "ghcr.io/nginx/nginx-unprivileged", tag = "1.31.11-alpine" }
            probes = {
              liveness  = { enabled = true, custom = true, spec = { tcpSocket = { port = 8080 }, periodSeconds = 30 } }
              readiness = { enabled = true, custom = true, spec = { tcpSocket = { port = 8080 }, periodSeconds = 30 } }
            }
            securityContext = local.status_security_context
            resources = {
              requests = { cpu = "5m", memory = "16Mi" }
              limits   = { memory = "32Mi" }
            }
          }
        }
      }
    }
    defaultPodOptions = {
      securityContext = {
        runAsNonRoot   = true
        runAsUser      = 65534 # nobody: has a passwd entry, which ssh needs
        runAsGroup     = 65534
        fsGroup        = 65534
        seccompProfile = { type = "RuntimeDefault" }
      }
    }
    serviceAccount = { report = {} }
    rbac = {
      roles = {
        # Reads cluster state, never Secrets
        reader = {
          type = "ClusterRole"
          rules = [
            { apiGroups = [""], resources = ["nodes", "pods", "persistentvolumeclaims"], verbs = ["get", "list"] },
            { apiGroups = ["argoproj.io"], resources = ["applications"], verbs = ["get", "list"] },
            { apiGroups = ["ceph.rook.io"], resources = ["cephclusters"], verbs = ["get", "list"] },
            { apiGroups = ["velero.io"], resources = ["backups", "backupstoragelocations", "schedules"], verbs = ["get", "list"] },
            { apiGroups = ["cert-manager.io"], resources = ["certificates"], verbs = ["get", "list"] },
            { apiGroups = ["gateway.networking.k8s.io"], resources = ["gateways", "httproutes"], verbs = ["get", "list"] },
          ]
        }
        # Writes only its own page (create cannot be limited by name)
        page = {
          type = "Role"
          rules = [
            { apiGroups = [""], resources = ["configmaps"], verbs = ["create"] },
            { apiGroups = [""], resources = ["configmaps"], resourceNames = ["status-page"], verbs = ["get", "update"] },
          ]
        }
      }
      bindings = {
        reader = {
          type     = "ClusterRoleBinding"
          roleRef  = { identifier = "reader" }
          subjects = [{ identifier = "report" }]
        }
        page = {
          type     = "RoleBinding"
          roleRef  = { identifier = "page" }
          subjects = [{ identifier = "report" }]
        }
      }
    }
    service = { main = { controller = "web", ports = { http = { port = 8080 } } } }
    route = {
      main = {
        parentRefs = [{ name = "gateway", namespace = "istio-system", sectionName = "https" }]
        hostnames  = ["status.${var.domain}"]
        rules      = [{ backendRefs = [{ identifier = "main", port = 8080 }] }]
      }
    }
    configMaps = {
      config = {
        data = {
          "report.py"   = file("${path.module}/status/report.py")
          "probes.json" = file("${path.module}/status/probes.json")
          "known_hosts" = file("${path.module}/status/known_hosts")
        }
      }
    }
    secrets = {
      ssh = {
        annotations = { "argocd.argoproj.io/sync-wave" = "-1" }
        stringData  = { id_ed25519 = "bao:secret/data/status/ssh#key" }
      }
      # Publish-only ntfy token (user status); the same value is in
      # monitoring-system/ntfy-status for ntfy itself. Both come from pass.
      ntfy = {
        annotations = { "argocd.argoproj.io/sync-wave" = "-1" }
        stringData  = { token = "bao:secret/data/status/ntfy#token" }
      }
    }
    persistence = {
      config = {
        type           = "configMap"
        identifier     = "config"
        advancedMounts = { report = { main = [{ path = "/etc/status/config", readOnly = true }] } }
      }
      ssh = {
        type           = "secret"
        identifier     = "ssh"
        defaultMode    = 256 # 0400
        advancedMounts = { report = { main = [{ path = "/etc/status/ssh", readOnly = true }] } }
      }
      ntfy = {
        type           = "secret"
        identifier     = "ntfy"
        defaultMode    = 256 # 0400
        advancedMounts = { report = { main = [{ path = "/etc/status/ntfy", readOnly = true }] } }
      }
      r2 = {
        type           = "secret"
        name           = "status-r2"
        defaultMode    = 256 # 0400
        advancedMounts = { report = { main = [{ path = "/etc/status/r2", readOnly = true }] } }
      }
      # Written by the report; optional so nginx starts before the first run
      page = {
        type           = "custom"
        volumeSpec     = { configMap = { name = "status-page", optional = true } }
        advancedMounts = { web = { main = [{ path = "/usr/share/nginx/html", readOnly = true }] } }
      }
      tmp = {
        type         = "emptyDir"
        globalMounts = [{ path = "/tmp" }]
      }
    }
  }
}
