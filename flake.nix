{
  description = "NixOS support for the CBWS cloud platform";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";

  outputs = {
    self,
    nixpkgs,
  }: let
    system = "x86_64-linux";
    pkgs = nixpkgs.legacyPackages.${system};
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

    formatter.${system} = pkgs.alejandra;
  };
}
