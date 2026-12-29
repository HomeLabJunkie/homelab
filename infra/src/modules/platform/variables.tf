variable "kubeconfig" {
  type = string
}

variable "control_plane_ips" {
  type = list(string)
}

variable "repository" {
  type = object({
    url      = string
    revision = string
  })
  default = {
    url      = "http://forgejo-http.forgejo:3000/ops/homelab.git"
    revision = "master"
  }
}

variable "recovery_mode" {
  type        = bool
  default     = false
  description = "Pause workload auto-sync and keep backups read-only while restoring data."
}

variable "domain" {
  type = string
}

variable "resource_prefix" {
  type = string
}

variable "ceph_replica_count" {
  type    = number
  default = 2
  validation {
    condition     = var.ceph_replica_count >= 1 && floor(var.ceph_replica_count) == var.ceph_replica_count
    error_message = "Ceph replica count must be a positive integer."
  }
}

variable "load_balancer_cidr" {
  type        = string
  description = "Application LoadBalancer subnet advertised by kube-vip and Tailscale."
}

variable "tailscale_login_server" {
  type        = string
  default     = null
  description = "Self-hosted control server (headscale) for the Tailscale subnet router. Null keeps the Tailscale SaaS. Changing it needs the tailscale/tailscale-state Secret deleted so the router logs in again."
}

variable "backup" {
  sensitive = true
  type = object({
    location = object({
      bucket   = string
      endpoint = string
      region   = string
    })
    # Garage on unraid: on site, for the frequent backups
    local_location = object({
      bucket   = string
      endpoint = string
      region   = string
    })
    credentials = object({
      repository_credentials       = string
      local_repository_credentials = string
      repository_password          = string
      usage = object({
        access_key_id     = string
        secret_access_key = string
      })
    })
  })
}

variable "backup_schedules" {
  type = map(object({
    schedule = string
    ttl      = string
    location = string
  }))
  description = "Velero schedules (cron in UTC), how long each keeps its backups, and where they go (default = R2, garage = unraid)."
  # Hourly backups kept 2 days for quick undo go to Garage on unraid: every
  # backup of a changing database adds new chunks, and on R2 they filled most
  # of the 10 GB free tier (2026-12-06). The daily one, kept 10 days, stays on
  # R2 as the off-site copy.
  default = {
    cluster = { schedule = "0 * * * *", ttl = "48h0m0s", location = "garage" }
    daily   = { schedule = "30 8 * * *", ttl = "240h0m0s", location = "default" } # 2:30 AM Central, before the Kured window
  }
}

variable "excluded_apps" {
  type        = list(string)
  default     = []
  description = "Files in apps/ (without .yaml) that this environment doesn't deploy."
}

variable "public_sso" {
  type        = bool
  default     = true
  description = "Serve Kanidm through the Cloudflare tunnel; false keeps it on the LAN gateway (staging, whose names Universal SSL doesn't cover)."
}

variable "extra_domains" {
  description = "Other domains whose apex and www are served through the public gateway and the tunnel."
  type        = list(string)
  default     = []
}
