include "root" {
  path = find_in_parent_folders("root.hcl")
}

inputs = {
  domain    = "staging.jeffriffle.com"
  zone_name = "jeffriffle.com"
}
