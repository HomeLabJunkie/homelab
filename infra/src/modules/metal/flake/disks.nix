{ lib, hostConfig, ... }:

let
  # Hosts with a separate Ceph disk set "ceph_partition": false: the OS takes
  # the whole disk and Rook uses the other (empty) disk instead.
  cephPartition = hostConfig.ceph_partition or true;
in
{
  disko.devices.disk.main = {
    type = "disk";
    device = hostConfig.disk or "/dev/sda";
    content = {
      type = "gpt";
      partitions = {
        ESP = {
          priority = 1;
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };
        root = {
          priority = 2;
          size = if cephPartition then "64G" else "100%";
          content = {
            type = "filesystem";
            format = "ext4";
            mountpoint = "/";
          };
        };
      }
      // lib.optionalAttrs cephPartition {
        data = {
          priority = 3;
          size = "100%";
          label = "rook-data";
          content = null;
        };
      };
    };
  };
}
