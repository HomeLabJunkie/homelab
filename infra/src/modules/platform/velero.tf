resource "kubernetes_namespace_v1" "velero" {
  metadata {
    name = "velero"
  }
}

# Keep backup credentials independent of OpenBao so Velero can restore it
resource "kubernetes_secret_v1" "velero_credentials" {
  for_each = toset(["velero-credentials", "velero-repo-credentials"])

  metadata {
    name      = each.key
    namespace = kubernetes_namespace_v1.velero.metadata[0].name
  }

  data = {
    velero-credentials = {
      cloud  = var.backup.credentials.repository_credentials
      garage = var.backup.credentials.local_repository_credentials
    }
    velero-repo-credentials = {
      repository-password = var.backup.credentials.repository_password
    }
  }[each.key]
}

resource "kubernetes_manifest" "velero" {
  depends_on = [kubernetes_secret_v1.velero_credentials]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "velero"
      namespace   = "argocd"
      annotations = { "argocd.argoproj.io/compare-options" = "IncludeMutationWebhook=true" }
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/vmware-tanzu/charts"
        chart          = "velero"
        targetRevision = "12.2.6"
        helm = {
          values = yamlencode({
            initContainers = [{
              name         = "aws-plugin"
              image        = "velero/velero-plugin-for-aws:v1.14.4"
              volumeMounts = [{ name = "plugins", mountPath = "/target" }]
            }]
            deployNodeAgent  = true
            nodeAgent        = { disableHostPath = true }
            snapshotsEnabled = false # Ceph CSI snapshots, not AWS EBS snapshots.
            configuration = {
              features = "EnableCSI"
              backupStorageLocation = [
                {
                  name       = "default"
                  provider   = "aws"
                  bucket     = var.backup.location.bucket
                  accessMode = var.recovery_mode ? "ReadOnly" : "ReadWrite"
                  config = {
                    region            = var.backup.location.region
                    s3Url             = var.backup.location.endpoint
                    checksumAlgorithm = ""
                  }
                },
                {
                  name       = "garage"
                  provider   = "aws"
                  bucket     = var.backup.local_location.bucket
                  accessMode = var.recovery_mode ? "ReadOnly" : "ReadWrite"
                  credential = { name = "velero-credentials", key = "garage" }
                  config = {
                    region            = var.backup.local_location.region
                    s3Url             = var.backup.local_location.endpoint
                    s3ForcePathStyle  = "true"
                    checksumAlgorithm = ""
                  }
                },
              ]
            }
            credentials = { existingSecret = "velero-credentials" }
            schedules = {
              for name, backup in var.backup_schedules : name => {
                disabled = var.recovery_mode
                schedule = backup.schedule
                template = merge(local.velero_backup_template, { ttl = backup.ttl, storageLocation = backup.location })
              }
            }
            metrics = {
              serviceMonitor = { enabled = true }
              # Alertmanager sends these to ntfy like every other alert. Only the
              # scheduled backups count: e2e tests make manual ones (no schedule label).
              prometheusRule = {
                enabled = true
                spec = [
                  {
                    alert = "VeleroBackupFailed"
                    # 1 = the schedule's latest backup succeeded; resolves on the next success
                    expr   = "velero_backup_last_status{schedule=~\"velero-.+\"} != 1"
                    for    = "5m"
                    labels = { severity = "warning" }
                    annotations = {
                      summary     = "Velero backup failed"
                      description = "The latest {{ $labels.schedule }} backup failed or partly failed. Check: velero backup describe --details on the newest backup of that schedule."
                    }
                  },
                  {
                    alert = "VeleroBackupOverdue"
                    # Hourly schedule: 3 missed runs; daily: a day and two hours
                    expr = join(" or ", [
                      "time() - velero_backup_last_successful_timestamp{schedule=\"velero-cluster\"} > 3 * 3600",
                      "time() - velero_backup_last_successful_timestamp{schedule=\"velero-daily\"} > 26 * 3600",
                    ])
                    for    = "15m"
                    labels = { severity = "critical" }
                    annotations = {
                      summary     = "No recent Velero backup"
                      description = "{{ $labels.schedule }} has not completed a backup in {{ $value | humanizeDuration }}."
                    }
                  },
                ]
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "velero" }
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

locals {
  velero_backup_template = {
    snapshotMoveData = true
    excludedNamespaces = [
      "argocd",
      "grafana",
      "istio-system",
      "loki",
      "monitoring-system",
      "velero",
    ]
  }
}
