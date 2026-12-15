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

variable "backup" {
  sensitive = true
  type = object({
    location = object({
      bucket   = string
      endpoint = string
      region   = string
    })
    credentials = object({
      repository_credentials = string
      repository_password    = string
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
  }))
  description = "Velero schedules (cron in UTC) and how long each keeps its backups."
  # Hourly backups kept 2 days for quick undo, plus a daily one kept 14 days.
  # Every backup of a changing database adds new chunks, so long hourly
  # retention filled most of R2's 10 GB free tier (2026-12-06).
  default = {
    cluster = { schedule = "0 * * * *", ttl = "48h0m0s" }
    daily   = { schedule = "30 8 * * *", ttl = "336h0m0s" } # 2:30 AM Central, before the Kured window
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
