# cbws-nix

Nix packages and NixOS modules for the [CBWS](https://cbws.cloud/) cloud platform, and a NixOS
image for CBWS Compute machines.

This is not an official CBWS project.

## Packages

| Package | What |
|---|---|
| `cbws-cli` | The `cbws` command line interface, plus `docker-credential-cbws` |
| `cbws-compute-agent` | The guest agent for Compute machines |

Both are repackaged from the `.deb` files on `apt.cbws.cloud`, for `x86_64-linux` only.

```sh
nix run github:Marlinc/cbws-nix#cbws-cli -- --help
```

The apt repository only keeps the latest version of each package, so a workflow checks for new
versions every day and updates the pins. An old revision of this flake stops building once CBWS
publishes a newer release.

The CLI's `.deb` includes the Apache 2.0 licence. The agent's `.deb` has no licence information,
so the package doesn't claim one.

## NixOS modules

```nix
{
  inputs.cbws.url = "github:Marlinc/cbws-nix";

  outputs = { nixpkgs, cbws, ... }: {
    nixosConfigurations.example = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        cbws.nixosModules.default
        {
          cbws.platform.enable = true;
          cbws.computeAgent = {
            enable = true;
            sshLogin.enable = true;
          };
          cbws.cli.enable = true;
        }
      ];
    };
  };
}
```

`cbws.platform`
: Settings for running on CBWS Compute. Adds the key exchange the platform console needs to
  sshd. On machines with a static address, `metadataRoute` adds the on-link route to the
  metadata service that DHCP otherwise provides.

`cbws.computeAgent`
: Runs the guest agent. The agent lets the platform run commands on the machine as root, which
  is what it is for. Switch features off with `disable = [ "exec" "forward" ]`.
  `sshLogin.enable` lets you log in from the CBWS console with the platform's short-lived
  certificates. `machineLogs` sends the journal to the project's logging service.

`cbws.cli`
: Installs the CLI.

## Image

The image is NixOS 26.05 with cloud-init, the agent and the CLI. Its configuration is
[`image/configuration.nix`](image/configuration.nix).

- Networking is DHCP for IPv4 and DHCPv6 plus router advertisements for IPv6, on any ethernet
  interface.
- cloud-init (OpenStack data source) sets the hostname and the SSH keys for `root`, and runs
  user data: users, `write_files`, `runcmd` and so on.
- The platform console logs in as `root` with its certificates.
- The root filesystem grows to fill the disk on first boot.
- Machines boot with BIOS. The disk has an EFI partition as well, so the image also boots
  with UEFI.

To use the image in your own project, build it there. It ends up in the image family
`projects/<project>/families/nixos-2605`:

```sh
export CBWS_PROJECT=my-project
packer init images/
packer build images/
```

The build needs Nix on the machine running Packer. It starts an Ubuntu machine, replaces it
with NixOS using [nixos-anywhere](https://github.com/nix-community/nixos-anywhere), takes an
image of the disk and deletes the machine. The disk is imaged before NixOS has ever booted, so
host keys and the machine id are generated per machine.

Then start a machine from it:

```sh
cbws compute machines create my-machine zones/nl-ein-1/types/g4.1 \
  --image projects/my-project/families/nixos-2605 --ssh-key ~/.ssh/id_ed25519.pub
ssh root@<address>
```

The configuration on the machine is yours from there. To manage it with your own flake, start
from `image/configuration.nix`. Keep the `/` and `/boot` file systems mounted by label; the disk
is `sda` or `vda` depending on the machine type.

## CI

| Workflow | When |
|---|---|
| `ci.yml` | Push and pull request: `nix flake check` and the image build |
| `update.yml` | Daily: update the package pins |
| `image.yml` | Weekly and by hand: build a new image with Packer |

The image workflow authenticates with
[cbws-auth-action](https://github.com/Marlinc/cbws-auth-action) through workload identity
federation, so no CBWS key is stored in GitHub. It uses the repository variables
`CBWS_PROVIDER`, `CBWS_SERVICE_ACCOUNT` and `CBWS_IMAGE_PROJECT`.
