{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cbws.registry;
  cli = config.cbws.cli.package;
  helpers = lib.genAttrs cfg.hosts (_: "cbws");

  # Add our credHelpers to a user's Docker config without touching anything
  # else in it.
  dockerConfig = user: let
    home = config.users.users.${user}.home;
    group = config.users.users.${user}.group;
  in ''
    file=${lib.escapeShellArg home}/.docker/config.json
    install -d -m 0700 -o ${user} -g ${group} "$(dirname "$file")"
    [ -s "$file" ] || echo '{}' > "$file"
    ${pkgs.jq}/bin/jq --argjson h ${lib.escapeShellArg (builtins.toJSON helpers)} \
      '.credHelpers = ((.credHelpers // {}) + $h)' "$file" > "$file.tmp"
    mv "$file.tmp" "$file"
    chown ${user}:${group} "$file"
    chmod 0600 "$file"
  '';
in {
  options.cbws.registry = {
    enable = lib.mkEnableOption ''
      authentication to the CBWS container registry with the machine's service
      account, through the docker-credential-cbws helper from the CLI
    '';

    hosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = ["nl-ein.registry.cbws.cloud"];
      description = "Registry hosts to use the helper for.";
    };

    dockerUsers = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = ["root"];
      description = ''
        Users whose ~/.docker/config.json gets the helper. Docker reads
        credential helpers per user. Existing settings in the file are kept.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    cbws.cli.enable = true;

    # podman, skopeo, buildah and anything else using containers/image.
    # containers-auth.json stays first, so `podman login` still wins.
    environment.etc."containers/registries.conf.d/50-cbws.conf".text = ''
      credential-helpers = ["containers-auth.json", "cbws"]
    '';

    system.activationScripts.cbwsDockerCredHelpers = {
      deps = ["users"];
      text = lib.concatMapStrings dockerConfig cfg.dockerUsers;
    };

    # Units don't see environment.systemPackages, and oci-containers pull
    # from inside their unit. The helper also runs getent.
    systemd.services = lib.mapAttrs' (name: _:
      lib.nameValuePair "${config.virtualisation.oci-containers.backend}-${name}" {
        path = [cli pkgs.getent];
      })
    config.virtualisation.oci-containers.containers;
  };
}
