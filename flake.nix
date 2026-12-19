{
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    nixie.url = "github:khuedoan/nixie/master";
  };

  outputs =
    {
      nixpkgs,
      nixpkgs-unstable,
      nixie,
      ...
    }:
    let
      system = "x86_64-linux";

      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs-unstable.legacyPackages.${system}) just mdbook mdbook-mermaid;
    in
    {
      formatter.${system} = pkgs.nixfmt-tree;

      # The controller VM's own system; apply it there with `just controller`
      nixosConfigurations.nix-ctl = nixpkgs.lib.nixosSystem {
        modules = [ ./controller/configuration.nix ];
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = with pkgs; [
          nixie.packages.${system}.default
          just
          (python3.withPackages (ps: with ps; [
            cloudflare
            hvac
            kanidm
            pyyaml
            requests
          ]))
          go
          golangci-lint
          jq
          kanidm_1_12 # match the server version in infra/src/modules/platform/kanidm.tf
          kubectl
          kubelogin-oidc
          kubernetes-helm
          mdbook
          mdbook-mermaid
          nixfmt-tree
          ruff
          openssh
          opentofu
          pass
          terragrunt
          velero
        ];
      };
    };
}
