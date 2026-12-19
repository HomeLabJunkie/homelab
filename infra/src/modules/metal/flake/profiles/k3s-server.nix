{
  config,
  lib,
  pkgs,
  hostConfig,
  k3s,
  ...
}:

{
  # TODO revisit THP after HA testing
  boot.kernelParams = [ "transparent_hugepage=never" ];

  # k3s requires these to route traffic between pods and services.
  boot.kernelModules = [ "br_netfilter" ];
  boot.kernel.sysctl = {
    "net.ipv4.ip_forward" = 1;
    "net.bridge.bridge-nf-call-iptables" = 1;
  };

  networking.firewall = {
    # https://docs.k3s.io/installation/requirements#inbound-rules-for-k3s-nodes
    allowedTCPPorts = [
      6443 # Kubernetes API server
      10250 # kubelet
      2379 # etcd client
      2380 # etcd peer
      80 # HTTP ingress
      443 # HTTPS ingress
    ];
    allowedUDPPorts = [
      8472 # flannel VXLAN
    ];
    # Metrics are reachable only from cluster pods and nodes.
    extraCommands = lib.concatMapStringsSep "\n" (
      source:
      "iptables -A nixos-fw -s ${source} -p tcp -m multiport --dports 9100,2381,10257,10259 -j nixos-fw-accept"
    ) ([ "10.42.0.0/16" ] ++ k3s.nodeIPs);
  };

  systemd.services.k3s.unitConfig = lib.mkIf (!k3s.clusterInit) {
    ConditionPathExists = config.services.k3s.tokenFile;
    RequiresMountsFor = "/var/lib/rancher/k3s";
  };

  # kubectl sign-in with Kanidm (client "kubernetes" in sso.py, admins only).
  # The API server keeps working without Kanidm: it retries the issuer in the
  # background, and the k3s admin certificate on the controller still works.
  environment.etc."rancher/k3s/authentication-config.yaml" = lib.mkIf (k3s.oidcIssuer != null) {
    text = builtins.toJSON {
      apiVersion = "apiserver.config.k8s.io/v1";
      kind = "AuthenticationConfiguration";
      # Kanidm gives every OAuth2 client its own issuer (.../oauth2/openid/<client>),
      # so each client that passes tokens to the API server gets its own entry:
      # kubernetes (kubectl through kubelogin) and headlamp (the web UI)
      jwt = map (client: {
        issuer = {
          url = "${builtins.dirOf k3s.oidcIssuer}/${client}";
          audiences = [ client ];
        };
        claimMappings = {
          username.expression = "'oidc:' + claims.preferred_username";
          # Kanidm may send groups as name@domain; keep the name. Claims are
          # untyped, so dyn() is needed before map() (checked against a real
          # kube-apiserver: without it the API server refuses to start)
          groups.expression = "has(claims.groups) ? dyn(claims.groups).map(g, 'oidc:' + string(g).split('@')[0]) : []";
          uid.expression = "claims.sub";
        };
      }) [ "kubernetes" "headlamp" ];
    };
  };

  services.k3s = {
    enable = true;
    role = "server";
    # Kubernetes minor version, raised one step at a time (staging first);
    # patch releases come with nixpkgs updates
    package = pkgs.k3s_1_37;
    manifests.gateway-api.source = pkgs.fetchurl {
      url = "https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.0/standard-install.yaml";
      hash = "sha256-akAp5mFEbWSt2GagDs3EDBQhm2h3erYUxc2qwK20gfE=";
    };
    manifests.oidc-admins = lib.mkIf (k3s.oidcIssuer != null) {
      content = {
        apiVersion = "rbac.authorization.k8s.io/v1";
        kind = "ClusterRoleBinding";
        metadata.name = "oidc-admins";
        roleRef = {
          apiGroup = "rbac.authorization.k8s.io";
          kind = "ClusterRole";
          name = "cluster-admin";
        };
        subjects = [
          {
            apiGroup = "rbac.authorization.k8s.io";
            kind = "Group";
            name = "oidc:admins";
          }
        ];
      };
    };
    clusterInit = k3s.clusterInit;
    serverAddr = if k3s.clusterInit then "" else "https://${k3s.vip}:6443";
    tokenFile = if k3s.clusterInit then null else "/var/lib/rancher/k3s/server/token";
    disable = [
      "traefik" # Use Istio for Gateway API
      "servicelb" # Use kube-vip for LoadBalancer services
      "local-storage" # use Rook Ceph for storage
      # k3s 1.37+ installs its own Gateway API CRDs and takes over existing ones;
      # keep the version pinned above (removing them would delete every route)
      "gateway-api-crd"
    ];
    extraFlags = [
      "--secrets-encryption"
      "--etcd-expose-metrics"
      "--kube-controller-manager-arg=bind-address=0.0.0.0"
      "--kube-scheduler-arg=bind-address=0.0.0.0"
      "--node-ip=${hostConfig.ip}"
      "--tls-san=${k3s.vip}"
      "--cluster-cidr=10.42.0.0/16"
      "--service-cidr=10.43.0.0/16"
    ]
    ++ lib.optional (
      k3s.oidcIssuer != null
    ) "--kube-apiserver-arg=authentication-config=/etc/rancher/k3s/authentication-config.yaml";
  };
}
