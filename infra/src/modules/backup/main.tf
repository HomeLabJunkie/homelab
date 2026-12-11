resource "random_password" "backup_repository" {
  length = 32

  lifecycle {
    prevent_destroy = true
  }
}

resource "cloudflare_r2_bucket" "backup" {
  account_id = var.cloudflare_account_id
  name       = "${var.resource_prefix}-backup"

  lifecycle {
    prevent_destroy = true
  }
}

data "cloudflare_account_api_token_permission_groups_list" "r2" {
  account_id = var.cloudflare_account_id
  scope      = "com.cloudflare.edge.r2.bucket"
}

# The status report only reads the bucket, to sum how much of R2 it uses
resource "cloudflare_account_token" "backup_usage" {
  account_id = var.cloudflare_account_id
  name       = "${var.resource_prefix}-backup-usage"
  policies = [{
    effect = "allow"
    permission_groups = [
      for group in data.cloudflare_account_api_token_permission_groups_list.r2.result : { id = group.id }
      if group.name == "Workers R2 Storage Bucket Item Read"
    ]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${var.cloudflare_account_id}_default_${cloudflare_r2_bucket.backup.name}" = "*"
    })
  }]
}

# Velero only gets object read/write on its own bucket
resource "cloudflare_account_token" "backup" {
  account_id = var.cloudflare_account_id
  name       = "${var.resource_prefix}-backup"
  policies = [{
    effect = "allow"
    permission_groups = [
      for group in data.cloudflare_account_api_token_permission_groups_list.r2.result : { id = group.id }
      if group.name == "Workers R2 Storage Bucket Item Write"
    ]
    resources = jsonencode({
      "com.cloudflare.edge.r2.bucket.${var.cloudflare_account_id}_default_${cloudflare_r2_bucket.backup.name}" = "*"
    })
  }]
}
