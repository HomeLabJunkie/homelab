variable "cloudflare_account_id" {
  type = string
}

variable "resource_prefix" {
  type = string
}

variable "domain" {
  type = string
}

variable "zone_id" {
  type = string
}

variable "extra_zone_ids" {
  description = "Zone IDs of other domains whose apex and www point at this tunnel, keyed by domain."
  type        = map(string)
  default     = {}
}
