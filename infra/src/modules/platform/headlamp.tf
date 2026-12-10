# Headlamp: Kubernetes web UI on the LAN gateway. Sign-in is Kanidm SSO (client
# "headlamp", admins only); Headlamp passes the user's ID token to the API server,
# which trusts that issuer (metal flake, k3s-server.nix), so each user gets their
# own RBAC. Headlamp's own ServiceAccount has no cluster permissions.
resource "kubernetes_manifest" "headlamp" {
  depends_on = [kubernetes_manifest.headlamp_resources]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "headlamp"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "https://kubernetes-sigs.github.io/headlamp/"
        chart          = "headlamp"
        targetRevision = "0.46.0"
        helm = {
          releaseName = "headlamp"
          values = yamlencode({
            config = {
              baseURL = ""
              oidc = {
                secret         = { create = false }
                externalSecret = { enabled = true, name = "headlamp-oidc", hasScopes = true }
                # Only switch the matching flags on; the values come from the secret
                callbackURL = "https://headlamp.${var.domain}/oidc-callback"
                usePKCE     = true # Kanidm requires PKCE
              }
            }
            # Users act with their own RBAC; the pod itself gets nothing
            clusterRoleBinding = { create = false }
            securityContext = {
              runAsNonRoot             = true
              privileged               = false
              runAsUser                = 100
              runAsGroup               = 101
              allowPrivilegeEscalation = false
              readOnlyRootFilesystem   = true
              capabilities             = { drop = ["ALL"] }
            }
            podSecurityContext = { seccompProfile = { type = "RuntimeDefault" } }
            resources = {
              requests = { cpu = "10m", memory = "64Mi" }
              limits   = { memory = "256Mi" }
            }
            httpRoute = {
              enabled = true
              parentRefs = [{
                name        = "gateway"
                namespace   = "istio-system"
                sectionName = "https"
              }]
              hostnames = ["headlamp.${var.domain}"]
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "headlamp" }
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

resource "kubernetes_manifest" "headlamp_resources" {
  depends_on = [kubernetes_manifest.openbao]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name        = "headlamp-resources"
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
          releaseName = "headlamp-resources"
          values = yamlencode({
            global = { createDefaultServiceAccount = false }
            secrets = {
              headlamp-oidc = {
                forceRename = "headlamp-oidc"
                stringData = {
                  OIDC_CLIENT_ID     = "headlamp"
                  OIDC_CLIENT_SECRET = "bao:secret/data/headlamp/sso#client_secret"
                  OIDC_ISSUER_URL    = "https://auth.${var.domain}/oauth2/openid/headlamp"
                  OIDC_SCOPES        = "openid,profile,email,groups"
                  OIDC_CALLBACK_URL  = "https://headlamp.${var.domain}/oidc-callback"
                  OIDC_USE_PKCE      = "true"
                }
              }
            }
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "headlamp" }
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
