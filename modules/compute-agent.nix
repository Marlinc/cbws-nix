{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.cbws.computeAgent;
  sshdConfigD = "/etc/ssh/sshd_config.d";

  # The agent starts reading the journal at the beginning of the current boot,
  # but the logging service rejects entries older than about an hour. On a
  # machine that has been up longer than that, the first batch is refused and
  # nothing is ever sent. Start just inside the window instead, but only when
  # the agent has no cursor of its own yet.
  seedLogCursor = pkgs.writeShellScript "cbws-compute-agent-seed-log-cursor" ''
    set -eu
    dir="''${STATE_DIRECTORY:-/var/lib/cbws-compute-agent}"
    file="$dir/machine-logs.cursor"
    [ -e "$file" ] && exit 0

    cursor=$(${pkgs.systemd}/bin/journalctl --until "45 min ago" --lines=1 \
      --show-cursor --quiet --no-pager 2>/dev/null \
      | ${pkgs.gnused}/bin/sed -n "s/^-- cursor: //p") || cursor=""
    [ -z "$cursor" ] && exit 0

    umask 077
    mkdir -p "$dir"
    printf 'journal:%s\n' "$cursor" > "$file.tmp"
    mv -f "$file.tmp" "$file"
  '';
in {
  options.cbws.computeAgent = {
    enable = lib.mkEnableOption "the CBWS Compute guest agent";

    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../pkgs/cbws-compute-agent.nix {};
      defaultText = lib.literalExpression "cbws-compute-agent";
    };

    address = lib.mkOption {
      type = lib.types.str;
      default = "169.254.169.254:80";
      description = "Address of the metadata service the agent opens its tunnel to.";
    };

    logLevel = lib.mkOption {
      type = lib.types.enum ["debug" "info" "warn" "error"];
      default = "info";
    };

    disable = lib.mkOption {
      type = lib.types.listOf (lib.types.enum ["exec" "forward"]);
      default = [];
      description = ''
        Agent features to switch off. `exec` lets the platform run commands on
        the machine (and is needed for SSH login), `forward` forwards
        connections into it.
      '';
    };

    platformTelemetry = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Send the agent's own metrics, traces and logs to the platform.";
    };

    machineLogs = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Send the machine's journal to the project's logging service. The
        machine's service account needs the logging writer role.
      '';
    };

    loggingEndpoint = lib.mkOption {
      type = lib.types.str;
      default = "logging.cbws.cloud:443";
    };

    sshLogin.enable = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Let the platform log in over SSH with its short-lived certificates.
        The agent writes ${sshdConfigD}/50-cbws-login.conf; this makes sshd
        include that directory, which NixOS does not do by default.
      '';
    };

    environment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = {};
      example = {OTEL_METRICS_EXPORTER = "prometheus";};
      description = "Extra environment variables for the agent.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = cfg.sshLogin.enable -> config.services.openssh.enable;
        message = "cbws.computeAgent.sshLogin needs services.openssh.enable.";
      }
      {
        assertion = cfg.sshLogin.enable -> !(lib.elem "exec" cfg.disable);
        message = "cbws.computeAgent.sshLogin needs the exec feature.";
      }
    ];

    environment.systemPackages = [cfg.package];

    # Appended after the generated config, so the drop-in can add settings
    # but not override ones declared in NixOS.
    services.openssh.extraConfig = lib.mkIf cfg.sshLogin.enable ''
      Include ${sshdConfigD}/*.conf
    '';

    systemd.tmpfiles.rules = lib.mkIf cfg.sshLogin.enable [
      "d ${sshdConfigD} 0755 root root -"
    ];

    systemd.services.cbws-compute-agent = {
      description = "CBWS Compute agent";
      # On first boot the agent would otherwise test its sshd drop-in before
      # the host keys exist, conclude sshd rejects it, and not try again.
      after = ["network-online.target"] ++ lib.optional cfg.sshLogin.enable "sshd-keygen.service";
      wants = ["network-online.target"];
      wantedBy = ["multi-user.target"];
      startLimitIntervalSec = 0;

      # The agent validates its sshd drop-in with `sshd -t`.
      path = lib.optional cfg.sshLogin.enable config.services.openssh.package;

      environment =
        {
          CBWS_AGENT_LOG_LEVEL = cfg.logLevel;
          CBWS_AGENT_LOGGING_ENDPOINT = cfg.loggingEndpoint;
          CBWS_AGENT_DELEGATED_CGROUP = "1";
        }
        // lib.optionalAttrs (cfg.disable != []) {
          CBWS_AGENT_DISABLE = lib.concatStringsSep "," cfg.disable;
        }
        // lib.optionalAttrs (!cfg.platformTelemetry) {
          CBWS_AGENT_PLATFORM_TELEMETRY = "false";
        }
        // lib.optionalAttrs cfg.machineLogs {
          CBWS_AGENT_MACHINE_LOGS = "true";
        }
        // cfg.environment;

      # Mirrors the unit shipped in the .deb.
      serviceConfig = {
        Type = "notify";
        NotifyAccess = "main";
        ExecStart = "${lib.getExe cfg.package} -address ${cfg.address}";
        ExecStartPre = lib.mkIf cfg.machineLogs ["-${seedLogCursor}"];
        StateDirectory = "cbws-compute-agent";
        StateDirectoryMode = "0700";
        Restart = "always";
        RestartSec = "10s";
        CPUWeight = 20;
        IOWeight = 20;
        OOMScoreAdjust = 500;
        Delegate = true;
        OOMPolicy = "continue";
        WatchdogSec = "60s";
      };
    };
  };
}
