{ hostConfig, network, ... }:

{
  networking = {
    useDHCP = false;
    useNetworkd = true;
  };

  # Arm Wake-on-LAN so Nixie's magic packets can power nodes on for reinstalls.
  # The naming policies repeat systemd's 99-default.link, which this file replaces.
  systemd.network.links."10-uplink" = {
    matchConfig.PermanentMACAddress = hostConfig.mac_address;
    linkConfig = {
      WakeOnLan = "magic";
      NamePolicy = "keep kernel database onboard slot path";
      AlternativeNamesPolicy = "database onboard slot path";
      MACAddressPolicy = "persistent";
    };
  };

  systemd.network.networks."10-uplink" = {
    matchConfig.MACAddress = hostConfig.mac_address;
    address = [ "${hostConfig.ip}/${toString network.prefix_length}" ];
    gateway = [ network.gateway ];
    dns = [
      "8.8.8.8"
      "1.1.1.1"
    ];
    networkConfig = {
      DHCP = "ipv6";
      IPv6AcceptRA = true;
      KeepConfiguration = "static";
    };
  };
}
