locals {
  extra_hosts = flatten([for domain in var.extra_domains : [domain, "www.${domain}"]])
}

resource "kubernetes_manifest" "istio" {
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "istio"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/istio/release/charts"
        chart          = "base"
        targetRevision = "1.32.2"
        helm           = { releaseName = "istio" }
        }, {
        repoURL        = "ghcr.io/istio/release/charts"
        chart          = "istiod"
        targetRevision = "1.32.2"
        helm = {
          releaseName = "istio"
          values = yamlencode({
            profile = "ambient"
            # TODO: Revisit resource sizing after measuring usage.
            resources = { requests = { cpu = "100m", memory = "128Mi" } }
            meshConfig = {
              # JSON access log for the gateways, turned on by the Telemetry in istio-resources.
              # The path leaves out the query string, so OIDC codes and tokens are never logged.
              extensionProviders = [{
                name = "gateway-access-log"
                envoyFileAccessLog = {
                  path = "/dev/stdout"
                  logFormat = {
                    labels = {
                      start_time     = "%START_TIME%"
                      method         = "%REQ(:METHOD)%"
                      host           = "%REQ(:AUTHORITY)%"
                      path           = "%PATH(NQ)%"
                      protocol       = "%PROTOCOL%"
                      status         = "%RESPONSE_CODE%"
                      response_flags = "%RESPONSE_FLAGS%"
                      duration_ms    = "%DURATION%"
                      bytes_received = "%BYTES_RECEIVED%"
                      bytes_sent     = "%BYTES_SENT%"
                      # Visitor address as Cloudflare saw it; empty for LAN/VPN requests
                      client_ip     = "%REQ(CF-CONNECTING-IP)%"
                      downstream_ip = "%DOWNSTREAM_REMOTE_ADDRESS_WITHOUT_PORT%"
                      user_agent    = "%REQ(USER-AGENT)%"
                      upstream_host = "%UPSTREAM_HOST%"
                      route         = "%ROUTE_NAME%"
                    }
                  }
                }
              }]
            }
          })
        }
        }, {
        repoURL        = "ghcr.io/istio/release/charts"
        chart          = "cni"
        targetRevision = "1.32.2"
        helm = {
          releaseName = "istio-cni"
          values = yamlencode({
            profile = "ambient"
            global  = { platform = "k3s" }
          })
        }
        }, {
        repoURL        = "ghcr.io/istio/release/charts"
        chart          = "ztunnel"
        targetRevision = "1.32.2"
        helm = {
          releaseName = "ztunnel"
          values = yamlencode({
            resources = { requests = { memory = "128Mi" } }
          })
        }
      }]
      destination = { name = "in-cluster", namespace = "istio-system" }
      ignoreDifferences = concat(local.ignore_differences, [
        for name in ["istio-validator-istio-system", "istiod-default-validator"] : {
          group             = "admissionregistration.k8s.io"
          kind              = "ValidatingWebhookConfiguration"
          name              = name
          jqPathExpressions = [".webhooks[].failurePolicy", ".webhooks[].clientConfig.caBundle"]
        }
      ])
      syncPolicy = merge(local.sync_policy, {
        automated = {
          enabled  = true
          prune    = true
          selfHeal = true
        }
        syncOptions = concat(local.sync_policy.syncOptions, ["RespectIgnoreDifferences=true"])
      })
    }
  }
  lifecycle {
    prevent_destroy = true
  }

  wait {
    fields = {
      "status.sync.status"   = "Synced"
      "status.health.status" = "Healthy"
    }
  }

  timeouts {
    create = "15m"
    update = "15m"
  }
}

resource "kubernetes_manifest" "istio_resources" {
  depends_on = [kubernetes_manifest.istio]
  manifest = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "istio-resources"
      namespace = "argocd"
    }
    spec = {
      project = kubernetes_manifest.system_project.manifest.metadata.name
      sources = [{
        repoURL        = "ghcr.io/bjw-s-labs/helm"
        chart          = "app-template"
        targetRevision = "5.5.2"
        helm = {
          releaseName = "istio-resources"
          values = yamlencode({
            global = { createDefaultServiceAccount = false }
            configMaps = {
              public-gateway = {
                forceRename = "public-gateway"
                data        = { service = yamlencode({ spec = { type = "ClusterIP" } }) }
              }
            }
            rawResources = merge({
              strict-mtls = {
                forceRename = "strict-mtls"
                manifest = {
                  apiVersion = "security.istio.io/v1"
                  kind       = "PeerAuthentication"

                  # Mesh-wide default.
                  spec = {
                    mtls = {
                      mode = "STRICT"
                    }
                  }
                }
              }

              gateway = {
                forceRename = "gateway"
                manifest = {
                  apiVersion = "gateway.networking.k8s.io/v1"
                  kind       = "Gateway"
                  metadata = {
                    namespace   = "istio-system"
                    annotations = { "cert-manager.io/cluster-issuer" = "acme" }
                  }
                  spec = {
                    gatewayClassName = "istio"
                    listeners = [{
                      name          = "http"
                      port          = 80
                      protocol      = "HTTP"
                      allowedRoutes = { namespaces = { from = "All" } }
                      }, {
                      name          = "https"
                      hostname      = "*.${var.domain}"
                      port          = 443
                      protocol      = "HTTPS"
                      tls           = { mode = "Terminate", certificateRefs = [{ name = "wildcard-tls" }] }
                      allowedRoutes = { namespaces = { from = "All" } }
                    }]
                  }
                }
              }
              public = {
                forceRename = "public"
                manifest = {
                  apiVersion = "gateway.networking.k8s.io/v1"
                  kind       = "Gateway"
                  metadata = {
                    namespace   = "istio-system"
                    annotations = { "external-dns.kubernetes.io/target" = "${var.resource_prefix}-tunnel.${var.domain}" }
                  }
                  spec = {
                    gatewayClassName = "istio"
                    infrastructure   = { parametersRef = { group = "", kind = "ConfigMap", name = "public-gateway" } }
                    listeners = concat([{
                      name          = "https"
                      hostname      = "*.${var.domain}"
                      port          = 443
                      protocol      = "HTTPS"
                      tls           = { mode = "Terminate", certificateRefs = [{ name = "wildcard-tls" }] }
                      allowedRoutes = { namespaces = { from = "All" } }
                      }, {
                      # The wildcard doesn't cover the apex (website, fb-search)
                      name          = "https-apex"
                      hostname      = var.domain
                      port          = 443
                      protocol      = "HTTPS"
                      tls           = { mode = "Terminate", certificateRefs = [{ name = "apex-tls" }] }
                      allowedRoutes = { namespaces = { from = "All" } }
                      }], [
                      for host in local.extra_hosts : {
                        name          = replace(host, ".", "-")
                        hostname      = host
                        port          = 443
                        protocol      = "HTTPS"
                        tls           = { mode = "Terminate", certificateRefs = [{ name = "extra-domains-tls" }] }
                        allowedRoutes = { namespaces = { from = "All" } }
                      }
                    ])
                  }
                }
              }
              apex-certificate = {
                forceRename = "apex"
                manifest = {
                  apiVersion = "cert-manager.io/v1"
                  kind       = "Certificate"
                  metadata   = { namespace = "istio-system" }
                  spec = {
                    secretName = "apex-tls"
                    issuerRef  = { kind = "ClusterIssuer", name = "acme" }
                    dnsNames   = [var.domain]
                  }
                }
              }
              # Access logs from both gateways (not from apps; ztunnel already logs connections)
              gateway-access-log = {
                forceRename = "gateway-access-log"
                manifest = {
                  apiVersion = "telemetry.istio.io/v1"
                  kind       = "Telemetry"
                  metadata   = { namespace = "istio-system" }
                  spec = {
                    targetRefs = [
                      for name in ["gateway", "public"] : { group = "gateway.networking.k8s.io", kind = "Gateway", name = name }
                    ]
                    accessLogging = [{ providers = [{ name = "gateway-access-log" }] }]
                  }
                }
              }
              # No proxy here sets Remote-User, so a request carrying it is spoofed
              deny-spoofed-remote-user = {
                forceRename = "deny-spoofed-remote-user"
                manifest = {
                  apiVersion = "security.istio.io/v1"
                  kind       = "AuthorizationPolicy"
                  metadata   = { namespace = "istio-system" }
                  spec = {
                    targetRefs = [{ group = "gateway.networking.k8s.io", kind = "Gateway", name = "public" }]
                    action     = "DENY"
                    rules      = [{ when = [{ key = "request.headers[remote-user]", values = ["*"] }] }]
                  }
                }
              }
              }, { for name, resource in {
                extra-domains-certificate = {
                  forceRename = "extra-domains"
                  manifest = {
                    apiVersion = "cert-manager.io/v1"
                    kind       = "Certificate"
                    metadata   = { namespace = "istio-system" }
                    spec = {
                      secretName = "extra-domains-tls"
                      issuerRef  = { kind = "ClusterIssuer", name = "acme" }
                      dnsNames   = local.extra_hosts
                    }
                  }
                }
            } : name => resource if length(var.extra_domains) > 0 })
          })
        }
      }]
      destination       = { name = "in-cluster", namespace = "istio-system" }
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
