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
  domain             = "jeffriffle.com"
  backup             = dependency.backup.outputs.backup
  ceph_replica_count = 3

  # Served by apps/omahasolutions.yaml
  extra_domains = ["omahasolutions.net"]

  # Subnet router logs in to headscale on the Pi 5 instead of Tailscale SaaS
  tailscale_login_server = "https://hs.jeffriffle.com"
}
