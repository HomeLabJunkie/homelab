{
  # Rook Ceph runs OSDs and the RBD CSI driver on the host kernel.
  boot.kernelModules = [
    "ceph"
    "rbd"
  ];

  # Ceph warns (MON_CLOCK_SKEW) when monitors drift more than 50 ms apart.
  # systemd-timesyncd follows one pool server per node and steps rarely, which
  # let one node drift over 20 ms; chrony combines several servers and corrects
  # continuously, keeping nodes within a few milliseconds of each other.
  services.chrony.enable = true;
}
