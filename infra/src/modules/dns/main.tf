data "cloudflare_zone" "zone" {
  filter = {
    name    = var.zone_name
    account = { id = var.cloudflare_account_id }
  }
}

data "cloudflare_zone" "extra" {
  for_each = toset(var.extra_domains)

  filter = {
    name    = each.value
    account = { id = var.cloudflare_account_id }
  }
}

data "cloudflare_account_api_token_permission_groups_list" "dns" {
  account_id = var.cloudflare_account_id
  scope      = "com.cloudflare.api.account.zone"
}

locals {
  dns_permission_groups = [
    for group in data.cloudflare_account_api_token_permission_groups_list.dns.result : { id = group.id }
    if contains(["Zone Read", "DNS Write"], group.name)
  ]
  dns_policies = [{
    effect            = "allow"
    permission_groups = local.dns_permission_groups
    resources = jsonencode({
      "com.cloudflare.api.account.zone.${data.cloudflare_zone.zone.id}" = "*"
    })
  }]
  # cert-manager also answers DNS challenges for the extra domains
  cert_manager_policies = [{
    effect            = "allow"
    permission_groups = local.dns_permission_groups
    resources = jsonencode({
      for zone in concat([data.cloudflare_zone.zone], values(data.cloudflare_zone.extra)) :
      "com.cloudflare.api.account.zone.${zone.id}" => "*"
    })
  }]
}

resource "cloudflare_account_token" "external_dns" {
  account_id = var.cloudflare_account_id
  name       = "${var.resource_prefix}-external-dns"
  policies   = local.dns_policies
}

resource "cloudflare_account_token" "cert_manager" {
  account_id = var.cloudflare_account_id
  name       = "${var.resource_prefix}-cert-manager"
  policies   = local.cert_manager_policies
}

resource "cloudflare_account_token" "ddns" {
  account_id = var.cloudflare_account_id
  name       = "${var.resource_prefix}-ddns"
  policies   = local.dns_policies
}

resource "cloudflare_dns_record" "extra" {
  for_each = var.extra_records

  zone_id = data.cloudflare_zone.zone.id
  name    = "${each.key}.${var.domain}"
  type    = each.value.type
  content = each.value.content
  ttl     = 1 # Auto
  proxied = each.value.proxied
}
