include "root" {
  path = find_in_parent_folders("root.hcl")
}

dependencies {
  paths = ["../argocd"]
}

dependency "cluster" {
  config_path = "../cluster"
}

dependency "backup" {
  config_path = "../backup"
}

inputs = {
  kubeconfig         = dependency.cluster.outputs.kubeconfig_path
  load_balancer_cidr = jsondecode(file("${get_terragrunt_dir()}/../cluster/config.json")).load_balancer_cidr
  control_plane_ips  = [for host in jsondecode(file("${get_terragrunt_dir()}/../metal/hosts.json")) : host.ip]
  domain             = "staging.jeffriffle.com"
  backup             = dependency.backup.outputs.backup
  ceph_replica_count = 3

  # One daily backup kept two days, on Garage: enough to test restores without
  # using the R2 free tier, which production shares (the backups e2e test still
  # covers R2)
  backup_schedules = {
    daily = { schedule = "30 8 * * *", ttl = "48h0m0s", location = "garage" }
  }

  # Apps that scrape, notify, pull private images or front personal data, so a
  # second copy of them must not run
  excluded_apps = ["fb-search", "immich", "omahasolutions", "overnights", "vaultwarden", "website"]

  # *.staging names can't go through the tunnel (Universal SSL covers one level),
  # so Kanidm stays on the LAN gateway, reached over Tailscale
  public_sso = false

  # Subnet router logs in to headscale on the Pi 5 instead of Tailscale SaaS
  tailscale_login_server = "https://hs.jeffriffle.com"
}
