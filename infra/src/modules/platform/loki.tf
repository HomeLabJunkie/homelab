resource "kubernetes_manifest" "loki" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "loki"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/grafana/helm-charts"
        chart          = "loki-stack"
        targetRevision = "2.10.3"
        helm = {
          releaseName = "loki"
          values = yamlencode({
            loki = {
              # TODO: Revisit resource sizing after measuring usage.
              resources = { requests = { cpu = "50m", memory = "128Mi" } }
              serviceMonitor = {
                enabled = true
              }
              persistence = {
                enabled = true
                size    = "2Gi"
              }
              # Keep 14 days; without this, logs are never deleted and fill the volume.
              # Merged into the chart's default config.
              config = {
                compactor     = { retention_enabled = true }
                limits_config = { retention_period = "336h" }
                # Each count query is split into 30-minute pieces and sharded about 16 ways,
                # so a dashboard of them overflows the default queue of 100
                # ("too many outstanding requests")
                query_scheduler = { max_outstanding_requests_per_tenant = 4096 }
              }
            }
            promtail = {
              resources = { requests = { cpu = "10m", memory = "32Mi" } }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "loki" }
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
