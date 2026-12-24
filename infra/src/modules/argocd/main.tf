terraform {
  required_providers {
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3.0"
    }
  }
}

variable "domain" {
  type = string
}

variable "kubeconfig" {
  type = string
}

provider "helm" {
  kubernetes = {
    config_path = var.kubeconfig
  }
}

resource "helm_release" "release" {
  name       = "argocd"
  namespace  = "argocd"
  repository = "oci://ghcr.io/argoproj/argo-helm"
  chart      = "argo-cd"
  version    = "10.20.14"
  values = [yamlencode({
    global = { domain = "argocd.${var.domain}" }
    configs = {
      rbac = {
        "policy.default" = "role:readonly"
        "policy.csv"     = "g, admins@${var.domain}, role:admin"
      }
      params = {
        "server.insecure"              = true
        "controller.diff.server.side"  = true
        "reposerver.parallelism.limit" = 1
      }
      cm = {
        "admin.enabled" = false
        "oidc.config" = yamlencode({
          name                     = "SSO"
          issuer                   = "https://auth.${var.domain}/oauth2/openid/argocd"
          clientID                 = "argocd"
          clientSecret             = "$argocd-sso:client_secret"
          requestedScopes          = ["openid", "profile", "email", "groups"]
          enablePKCEAuthentication = true
        })
        # Argo CD's default exclusions, minus core Endpoints: kube-prometheus-stack
        # ships Endpoints for the k3s control plane (no pods to select), and an
        # excluded kind is never synced, so those components were never scraped.
        "resource.exclusions" = yamlencode([
          { apiGroups = ["discovery.k8s.io"], kinds = ["EndpointSlice"] },
          { apiGroups = ["coordination.k8s.io"], kinds = ["Lease"] },
          {
            apiGroups = ["authentication.k8s.io", "authorization.k8s.io"]
            kinds = [
              "SelfSubjectReview", "TokenReview", "LocalSubjectAccessReview",
              "SelfSubjectAccessReview", "SelfSubjectRulesReview", "SubjectAccessReview",
            ]
          },
          { apiGroups = ["certificates.k8s.io"], kinds = ["CertificateSigningRequest"] },
          { apiGroups = ["cert-manager.io"], kinds = ["CertificateRequest"] },
          # Velero copies a Schedule's annotations, including Argo's tracking id, onto
          # every Backup it creates, so each running backup made the velero app show
          # Progressing. Backups are runtime records, never declared in Git.
          { apiGroups = ["velero.io"], kinds = ["Backup"] },
        ])
        "resource.ignoreResourceUpdatesEnabled" = true
        "resource.customizations.ignoreResourceUpdates.all" = yamlencode({
          jsonPointers = ["/status"]
        })
      }
    }
    server = {
      httproute = {
        enabled = true
        parentRefs = [{
          name        = "gateway"
          namespace   = "istio-system"
          sectionName = "https"
        }]
        hostnames = ["argocd.${var.domain}"]
      }
      metrics = { enabled = true, serviceMonitor = { enabled = false } }
    }
    dex = { enabled = false }
    # TODO: Revisit resource sizing after measuring usage.
    controller = {
      replicas = 1
      resources = {
        requests = { cpu = "100m", memory = "1Gi" }
        limits   = { memory = "2Gi" }
      }
      metrics = { enabled = true, serviceMonitor = { enabled = false } }
    }
    repoServer = {
      replicas = 1
      resources = {
        requests = { cpu = "100m", memory = "128Mi" }
        limits   = { memory = "512Mi" }
      }
      metrics = { enabled = true, serviceMonitor = { enabled = false } }
    }
    redis = { metrics = { enabled = true, serviceMonitor = { enabled = false } } }
  })]
  create_namespace = true
  atomic           = true
  wait             = true
  wait_for_jobs    = true
  timeout          = 600

  lifecycle {
    prevent_destroy = true
  }
}
