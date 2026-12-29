# nix-ctl: controller VM for the homelab cluster (VM on unraid)
{ pkgs, ... }:

let
  keys = [
    "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPKA7p/XkljSq3wl2C6OOTOhyH4/L1J4szvch6pQFpR/ jeff@laptops"
  ];

  # Nightly backup of what exists only on nix-ctl (pass store, GPG and SSH keys, cluster
  # settings). unraid fetches it over SSH with a key that can run nothing but this script,
  # then copies it to its backup share and both WD NAS boxes. The archive is encrypted to
  # the homelab-pass GPG key before it leaves the VM; restore with gpg --decrypt | tar xz.
  backupExport = pkgs.writeShellScript "nix-ctl-backup-export" ''
    set -euo pipefail
    export PATH=${pkgs.lib.makeBinPath [ pkgs.coreutils pkgs.gnutar pkgs.gzip pkgs.gnupg ]}
    cd /home/jeff
    items=()
    for p in .password-store .gnupg .ssh .config/homelab backups pass-backup set-cloudflare-creds; do
      [ -e "$p" ] && items+=("$p")
    done
    tar --create --gzip --file - --exclude='.gnupg/S.*' "''${items[@]}" 2>/dev/null |
      gpg --batch --quiet --trust-model always --encrypt --recipient DBE5CCADF85CC601
  '';
  backupKey = ''command="${backupExport}",restrict ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIIdhxMrJd+SfJJS12wWuMt2BXeJFxndSHL47U12qn+6u unraid-nix-backup'';
in
{
  imports = [ ./hardware-configuration.nix ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  networking.hostName = "nix-ctl";
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-lan" = {
    matchConfig.MACAddress = "02:4c:41:42:00:64";
    address = [ "192.168.0.100/23" ];
    gateway = [ "192.168.1.3" ];
    dns = [ "192.168.1.3" ];
    domains = [ "skynet" ];
  };
  # Nixie runs ProxyDHCP (67/4011), TFTP (69) and HTTP from here; LAN-only VM.
  networking.firewall.enable = false;

  time.timeZone = "America/Chicago";

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    trusted-users = [ "root" "jeff" ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  services.qemuGuest.enable = true;
  services.openssh = {
    enable = true;
    settings.PasswordAuthentication = false;
    settings.KbdInteractiveAuthentication = false;
  };

  users.users.jeff = {
    isNormalUser = true;
    extraGroups = [ "wheel" ];
    # Keep user services (the SSH agent Nixie uses) running between logins
    linger = true;
    openssh.authorizedKeys.keys = keys ++ [ backupKey ];
  };
  users.users.root.openssh.authorizedKeys.keys = keys;
  # Nixie needs sudo to bind privileged PXE ports.
  security.sudo.wheelNeedsPassword = false;

  # Nixie and the cluster scripts authenticate via SSH_AUTH_SOCK
  programs.ssh.startAgent = true;
  programs.ssh.extraConfig = "AddKeysToAgent yes";

  programs.direnv.enable = true;
  programs.direnv.nix-direnv.enable = true;

  # Credentials live in pass (GPG-encrypted); the agent caches the passphrase over SSH
  programs.gnupg.agent = {
    enable = true;
    pinentryPackage = pkgs.pinentry-curses;
    settings = {
      default-cache-ttl = 43200;
      max-cache-ttl = 43200;
    };
  };

  # VS Code Remote-SSH downloads a prebuilt server with its own Node.js; NixOS can't start
  # generic Linux binaries without this loader ("Could not start dynamically linked executable")
  programs.nix-ld.enable = true;

  environment.systemPackages = with pkgs; [ git vim curl jq htop tmux gh gnupg pass ];

  system.stateVersion = "26.05";
}
