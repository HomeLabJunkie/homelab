resource "kubernetes_manifest" "grafana" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "grafana"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/grafana-community/helm-charts"
        chart          = "grafana"
        targetRevision = "15.6.0"
        helm = {
          releaseName = "grafana"
          values = yamlencode({
            # Scrape Grafana's own metrics for the Grafana Overview dashboard
            serviceMonitor = { enabled = true }
            # Community dashboards from grafana.com, downloaded when Grafana starts.
            # Pinned revisions; the ${DS_PROMETHEUS} placeholder some of them carry becomes our Prometheus.
            dashboardProviders = {
              "dashboardproviders.yaml" = {
                apiVersion = 1
                providers = [{
                  name            = "community"
                  orgId           = 1
                  folder          = "Community"
                  type            = "file"
                  disableDeletion = true
                  editable        = false
                  options         = { path = "/var/lib/grafana/dashboards/community" }
                }]
              }
            }
            dashboards = {
              community = {
                for name, d in {
                  ceph-cluster        = { id = 2842, revision = 18 }
                  ceph-osd            = { id = 5336, revision = 9 }
                  ceph-pools          = { id = 5342, revision = 9 }
                  velero              = { id = 23838, revision = 1 }
                  cert-manager        = { id = 20842, revision = 3 }
                  node-exporter-full  = { id = 1860, revision = 46 }
                  istio-ztunnel       = { id = 21306, revision = 117 }
                  istio-control-plane = { id = 7645, revision = 349 }
                  argocd              = { id = 14584, revision = 1 }
                  } : name => {
                  gnetId     = d.id
                  revision   = d.revision
                  datasource = [{ name = "DS_PROMETHEUS", value = "prometheus" }] # the Prometheus data source uid
                }
              }
            }
            sidecar = {
              # TODO: Revisit resource sizing after measuring usage.
              resources = { requests = { cpu = "10m", memory = "32Mi" } }
              dashboards = {
                enabled         = true
                searchNamespace = "monitoring-system"
              }
              datasources = {
                enabled         = true
                searchNamespace = "monitoring-system"
              }
            }
            resources = {
              limits = {
                memory = "1Gi"
              }
              requests = {
                cpu    = "50m"
                memory = "256Mi"
              }
            }
            # Grafana's SQLite database (login sessions, user preferences, stars) on a
            # Ceph volume, so a restart or node drain no longer logs everyone out.
            # Dashboards still come from the sidecar and grafana.com, not the database.
            persistence = {
              enabled = true
              size    = "1Gi"
            }
            # A ReadWriteOnce volume can't be shared, so stop the old pod before starting the new one.
            # Same effect as Recreate for one replica; switching the type to Recreate fails
            # ArgoCD's server-side diff, because the live object keeps its rollingUpdate block.
            deploymentStrategy = {
              type          = "RollingUpdate"
              rollingUpdate = { maxSurge = 0, maxUnavailable = 1 }
            }
            # The chart's pod fsGroup (472) already gives Grafana the volume; skip the root chown init container
            initChownData = { enabled = false }
            "grafana.ini" = {
              auth = {
                disable_login_form = true
                # With auto_login, /login would send a signed-out user straight back to Kanidm
                # and sign them in again; land on the login page with auto login off instead
                signout_redirect_url = "https://grafana.${var.domain}/login?disableAutoLogin=true"
              }
              "auth.generic_oauth" = {
                allow_assign_grafana_admin = true
                auto_login                 = true # skip Grafana's "Sign in with SSO" page
                role_attribute_path        = "contains(groups[*], 'admins@${var.domain}') && 'GrafanaAdmin' || contains(groups[*], 'developers@${var.domain}') && 'Editor' || 'Viewer'"
                api_url                    = "https://auth.${var.domain}/oauth2/openid/grafana/userinfo"
                auth_url                   = "https://auth.${var.domain}/ui/oauth2"
                client_id                  = "grafana"
                client_secret              = "$__env{GRAFANA_SSO_CLIENT_SECRET}"
                enabled                    = true
                name                       = "SSO"
                scopes                     = "openid profile email groups"
                token_url                  = "https://auth.${var.domain}/oauth2/token"
                use_pkce                   = true
              }
              server = {
                root_url = "https://grafana.${var.domain}"
              }
            }
            envFromSecret = "grafana-secrets"
            route = {
              main = {
                enabled = true
                parentRefs = [{
                  name        = "gateway"
                  namespace   = "istio-system"
                  sectionName = "https"
                }]
                hostnames = ["grafana.${var.domain}"]
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "grafana" }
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

resource "kubernetes_manifest" "grafana_resources" {
  depends_on = [kubernetes_manifest.openbao]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "grafana-resources"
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
          releaseName = "grafana-resources"
          values = yamlencode({
            global = { createDefaultServiceAccount = false }
            secrets = {
              grafana-secrets = {
                forceRename = "grafana-secrets"
                stringData = {
                  GRAFANA_SSO_CLIENT_SECRET = "bao:secret/data/grafana/sso#client_secret"
                }
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "grafana" }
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
