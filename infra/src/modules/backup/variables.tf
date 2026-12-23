variable "cloudflare_account_id" {
  type = string
}

variable "resource_prefix" {
  type = string
}

# Garage on unraid. Its bucket and key are made with the garage CLI (no
# OpenTofu provider), and the key is kept in pass: see .envrc.
variable "garage_endpoint" {
  type    = string
  default = "http://192.168.1.9:3900"
}

variable "garage_access_key_id" {
  type = string
}

variable "garage_secret_access_key" {
  type      = string
  sensitive = true
}
