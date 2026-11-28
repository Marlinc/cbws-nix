{
  config,
  lib,
  ...
}: let
  cfg = config.cbws.platform;
in {
  options.cbws.platform = {
    enable = lib.mkEnableOption "settings for running as a CBWS Compute guest";

    metadataRoute = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = ''
          Add an on-link route to the metadata service. DHCP already provides
          one, so this is only needed on machines with a static address: the
          gateway does not forward traffic for 169.254.169.254.
        '';
      };

      network = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        example = "10-ens3";
        description = ''
          Name of the entry in systemd.network.networks to add the route to.
          networkd only applies the first matching .network file per link, so
          the route has to go into the existing one.
        '';
      };
    };
  };

  config = lib.mkIf cfg.enable {
    # The platform console only offers older key exchanges. group16-sha512 is
    # the strongest of them and is in OpenSSH's own default list.
    services.openssh.settings.KexAlgorithms = lib.mkDefault [
      "mlkem768x25519-sha256"
      "sntrup761x25519-sha512"
      "sntrup761x25519-sha512@openssh.com"
      "curve25519-sha256"
      "curve25519-sha256@libssh.org"
      "diffie-hellman-group-exchange-sha256"
      "diffie-hellman-group16-sha512"
    ];

    assertions = lib.optionals cfg.metadataRoute.enable [
      {
        assertion = config.networking.useNetworkd;
        message = "cbws.platform.metadataRoute needs networking.useNetworkd.";
      }
      {
        assertion = (config.systemd.network.networks.${toString cfg.metadataRoute.network}.matchConfig or {}) != {};
        message = "cbws.platform.metadataRoute.network must name an existing systemd.network.networks entry.";
      }
    ];

    systemd.network.networks = lib.mkIf (cfg.metadataRoute.enable && cfg.metadataRoute.network != null) {
      ${cfg.metadataRoute.network}.routes = [
        {
          Destination = "169.254.169.254/32";
          Scope = "link";
        }
      ];
    };
  };
}
