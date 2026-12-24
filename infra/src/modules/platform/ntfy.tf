resource "kubernetes_manifest" "ntfy" {
  depends_on = [kubernetes_manifest.openbao_resources]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "ntfy"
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
          releaseName = "ntfy"
          values = yamlencode({
            controllers = {
              main = {
                strategy = "Recreate"
                containers = {
                  main = {
                    image = { repository = "docker.io/binwiederhier/ntfy", tag = "v2.39.0" }
                    args  = ["serve"]
                    env = {
                      NTFY_BASE_URL            = "https://ntfy.${var.domain}"
                      NTFY_UPSTREAM_BASE_URL   = "https://ntfy.sh"
                      NTFY_BEHIND_PROXY        = "true"
                      NTFY_CACHE_FILE          = "/var/lib/ntfy/cache.db"
                      NTFY_AUTH_FILE           = "/var/lib/ntfy/auth.db"
                      NTFY_AUTH_DEFAULT_ACCESS = "deny-all"
                      # alerts: Alertmanager publishes; kuma: Uptime Kuma on pi5, publish only;
                      # status: the twice-daily status report, publish only;
                      # unraid: unraid's notification agent, publish only;
                      # jeff: the phone app, read-only
                      NTFY_AUTH_ACCESS = "alerts:alerts:rw,kuma:alerts:wo,status:alerts:wo,unraid:alerts:wo,jeff:alerts:ro"
                    }
                    envFrom = [{ secretRef = { name = "ntfy-auth" } }]
                    resources = {
                      requests = { cpu = "10m", memory = "32Mi" }
                      limits   = { memory = "128Mi" }
                    }
                    probes = {
                      liveness  = { enabled = true, custom = true, spec = { httpGet = { path = "/v1/health", port = 80 } } }
                      readiness = { enabled = true, custom = true, spec = { httpGet = { path = "/v1/health", port = 80 } } }
                    }
                  }
                }
              }
            }
            service = { main = { controller = "main", ports = { http = { port = 80 } } } }
            route = {
              main = {
                # Public (through the Cloudflare tunnel) so the phone gets alerts away from home;
                # anonymous access stays denied
                annotations = { "external-dns.kubernetes.io/cloudflare-proxied" = "true" }
                parentRefs  = [{ name = "public", namespace = "istio-system", sectionName = "https" }]
                hostnames   = ["ntfy.${var.domain}"]
                rules       = [{ backendRefs = [{ identifier = "main", port = 80 }] }]
              }
            }
            persistence = {
              data = {
                accessMode   = "ReadWriteOnce"
                size         = "1Gi"
                globalMounts = [{ path = "/var/lib/ntfy" }]
              }
            }
            secrets = {
              auth = {
                suffix      = "auth"
                annotations = { "argocd.argoproj.io/sync-wave" = "-1" }
                stringData = {
                  # jeff's password is in pass (homelab/<env>/openbao/monitoring-system/ntfy-jeff)
                  NTFY_AUTH_USERS  = "alerts:$${bao:secret/data/monitoring-system/ntfy#password_hash}:user,jeff:$${bao:secret/data/monitoring-system/ntfy-jeff#password_hash}:user,kuma:$${bao:secret/data/monitoring-system/ntfy-kuma#password_hash}:user,status:$${bao:secret/data/monitoring-system/ntfy-status-login#password_hash}:user,unraid:$${bao:secret/data/monitoring-system/ntfy-unraid#password_hash}:user"
                  NTFY_AUTH_TOKENS = "alerts:$${bao:secret/data/monitoring-system/ntfy#token},kuma:$${bao:secret/data/monitoring-system/ntfy-kuma#token},status:$${bao:secret/data/monitoring-system/ntfy-status#token},unraid:$${bao:secret/data/monitoring-system/ntfy-unraid#token}"
                  token            = "bao:secret/data/monitoring-system/ntfy#token"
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
