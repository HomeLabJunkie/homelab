include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  domain    = "jeffriffle.com"
  zone_name = "jeffriffle.com"

  extra_domains = ["omahasolutions.net"]
}
