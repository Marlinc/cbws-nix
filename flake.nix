{
  description = "NixOS support for the CBWS cloud platform";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-2611.url = "github:NixOS/nixpkgs/nixos-26.11";
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    nixpkgs-2611,
    disko,
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};

    releases = {
      "2605" = nixpkgs;
      "2611" = nixpkgs-2611;
    };

    stateVersion = release: "${builtins.substring 0 2 release}.${builtins.substring 2 2 release}";

    image = release: np: extra:
      np.lib.nixosSystem {
        inherit system;
        modules =
          [
            disko.nixosModules.disko
            self.nixosModules.default
            ./image/configuration.nix
            {system.stateVersion = stateVersion release;}
          ]
          ++ extra;
      };

    moduleTest = release: np:
      (np.lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.default
          {
            boot.isContainer = true;
            networking.useHostResolvConf = false;
            system.stateVersion = stateVersion release;
            services.openssh.enable = true;
            networking.useNetworkd = true;
            systemd.network.networks."10-ens3".matchConfig.Name = "ens3";
            cbws.platform = {
              enable = true;
              metadataRoute = {
                enable = true;
                network = "10-ens3";
              };
            };
            cbws.computeAgent = {
              enable = true;
              sshLogin.enable = true;
              machineLogs = true;
            };
            cbws.cli.enable = true;
            cbws.registry.enable = true;
            virtualisation.oci-containers.containers.app.image = "nl-ein.registry.cbws.cloud/example/app";
          }
        ];
      })
      .config
      .system
      .build
      .toplevel;
  in {
    packages.${system} = {
      cbws-cli = pkgs.callPackage ./pkgs/cbws-cli.nix {};
      cbws-compute-agent = pkgs.callPackage ./pkgs/cbws-compute-agent.nix {};
      default = self.packages.${system}.cbws-cli;
    };

    overlays.default = final: _prev: {
      cbws-cli = final.callPackage ./pkgs/cbws-cli.nix {};
      cbws-compute-agent = final.callPackage ./pkgs/cbws-compute-agent.nix {};
    };

    nixosModules = {
      default = ./modules;
      platform = ./modules/platform.nix;
      computeAgent = ./modules/compute-agent.nix;
      cli = ./modules/cli.nix;
      registry = ./modules/registry.nix;
    };

    nixosConfigurations =
      nixpkgs.lib.mapAttrs' (release: np: {
        name = "image-${release}";
        value = image release np [];
      })
      releases
      // nixpkgs.lib.concatMapAttrs (release: np:
        nixpkgs.lib.genAttrs' ["podman" "docker"] (backend:
          nixpkgs.lib.nameValuePair "e2e-${backend}-${release}"
          (image release np [(import ./e2e/configuration.nix backend)])))
      releases;

    checks.${system} =
      {
        inherit (self.packages.${system}) cbws-cli cbws-compute-agent;
      }
      // nixpkgs.lib.mapAttrs' (release: np: {
        name = "module-${release}";
        value = moduleTest release np;
      })
      releases;

    formatter.${system} = pkgs.alejandra;
  };
}
