output "backup" {
  sensitive = true
  value = {
    location = {
      bucket   = cloudflare_r2_bucket.backup.name
      endpoint = "https://${var.cloudflare_account_id}.r2.cloudflarestorage.com"
      region   = "auto"
    }
    local_location = {
      bucket   = "${var.resource_prefix}-backup"
      endpoint = var.garage_endpoint
      region   = "garage"
    }
    credentials = {
      repository_password = random_password.backup_repository.result
      # R2 S3 credentials from an API token: key ID = token ID, secret = SHA-256 of the token
      repository_credentials       = <<-EOF
        [default]
        aws_access_key_id = ${cloudflare_account_token.backup.id}
        aws_secret_access_key = ${sha256(cloudflare_account_token.backup.value)}
      EOF
      local_repository_credentials = <<-EOF
        [default]
        aws_access_key_id = ${var.garage_access_key_id}
        aws_secret_access_key = ${var.garage_secret_access_key}
      EOF
      # Read-only, for the status report's R2 usage figure
      usage = {
        access_key_id     = cloudflare_account_token.backup_usage.id
        secret_access_key = sha256(cloudflare_account_token.backup_usage.value)
      }
    }
  }
}
