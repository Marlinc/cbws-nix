{
  lib,
  modulesPath,
  ...
}: {
  imports = [
    (modulesPath + "/profiles/qemu-guest.nix")
    ./disk.nix
  ];

  # Machines boot in BIOS mode today; the ESP is there so the same disk also
  # boots under UEFI.
  boot.loader.grub = {
    enable = true;
    efiSupport = true;
    efiInstallAsRemovable = true;
  };
  boot.loader.timeout = 1;
  boot.growPartition = true;
  boot.kernelParams = ["console=tty1" "console=ttyS0,115200"];
  boot.initrd.availableKernelModules = ["virtio_scsi" "virtio_blk" "sd_mod" "sr_mod"];

  # Mount by label, not by the partitions disko created on the build
  # machine: the disk is sda or vda depending on the machine type.
  fileSystems."/" = lib.mkForce {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    autoResize = true;
  };
  fileSystems."/boot" = lib.mkForce {
    device = "/dev/disk/by-label/ESP";
    fsType = "vfat";
    options = ["umask=0077"];
  };

  networking.hostName = "";
  networking.useDHCP = false;
  networking.useNetworkd = true;
  systemd.network.networks."10-ethernet" = {
    matchConfig.Type = "ether";
    networkConfig = {
      DHCP = "yes";
      IPv6AcceptRA = true;
    };
  };

  services.cloud-init = {
    enable = true;
    network.enable = false;
    # Host keys are sshd-keygen's job. Letting cloud-init generate them too
    # races it on first boot.
    settings = {
      ssh_deletekeys = false;
      ssh_genkeytypes = [];

      # The NixOS default leaves out set_hostname, so a hostname from user
      # data never applies on first boot.
      cloud_init_modules = [
        "migrator"
        "seed_random"
        "bootcmd"
        "write-files"
        "growpart"
        "resizefs"
        "set_hostname"
        "update_hostname"
        "resolv_conf"
        "ca-certs"
        "rsyslog"
        "users-groups"
      ];

      # keys-to-console needs a helper script the package doesn't ship.
      cloud_final_modules = [
        "rightscale_userdata"
        "scripts-vendor"
        "scripts-per-once"
        "scripts-per-boot"
        "scripts-per-instance"
        "scripts-user"
        "ssh-authkey-fingerprints"
        "phone-home"
        "final-message"
        "power-state-change"
      ];
    };
  };

  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "prohibit-password";
      PasswordAuthentication = false;
    };
  };

  cbws.platform.enable = true;
  cbws.computeAgent = {
    enable = true;
    sshLogin.enable = true;
  };
  cbws.cli.enable = true;

  nix.settings.experimental-features = ["nix-command" "flakes"];

  system.stateVersion = "26.05";
}
