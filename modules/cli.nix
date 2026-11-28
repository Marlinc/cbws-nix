{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cbws.cli;
in {
  options.cbws.cli = {
    enable = lib.mkEnableOption "the cbws command line interface";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/cbws-cli.nix {};
      defaultText = lib.literalExpression "cbws-cli";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [cfg.package];
  };
}
