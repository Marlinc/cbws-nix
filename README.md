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

`cbws.registry`
: Lets Docker and Podman pull from the CBWS registry as the machine's service account, with
  no `docker login`. It sets up `docker-credential-cbws` from the CLI, which gets a token from
  the metadata service:
  - Podman, Skopeo and Buildah: `/etc/containers/registries.conf.d/50-cbws.conf`. A
    `podman login` still takes priority.
  - Docker: `credHelpers` in `~/.docker/config.json` of the users in `dockerUsers` (default
    `root`). The rest of the file is left alone.
  - `virtualisation.oci-containers` units get the helper on their `PATH`.

  The helper only answers for CBWS registry hosts, so other registries are not affected.
  Create the machine with `--service-account`, and give that account
  `services/registry.cbws.cloud/roles/reader` on the project with the images.

  ```nix
  {
    cbws.registry.enable = true;
    virtualisation.oci-containers.containers.app.image =
      "nl-ein.registry.cbws.cloud/my-project/my-repository/app:1.0";
  }
  ```

## Image

The image is NixOS with cloud-init, the agent and the CLI. Its configuration is
[`image/configuration.nix`](image/configuration.nix). There is one image family per NixOS
release: `nixos-2605` and `nixos-2611`.

Start a machine from the published images:

```sh
cbws compute machines create my-machine zones/nl-ein-1/types/g4.1 \
  --image projects/nixos-images/families/nixos-2611 \
  --ssh-key ~/.ssh/id_ed25519.pub
ssh root@<address>
```

`--userdata` takes a cloud-config file instead of `--ssh-key`.

- Networking is DHCP for IPv4 and DHCPv6 plus router advertisements for IPv6, on any ethernet
  interface.
- cloud-init (OpenStack data source) sets the hostname and the SSH keys for `root`, and runs
  user data: users, `write_files`, `runcmd` and so on.
- The platform console logs in as `root` with its certificates.
- `cbws.registry` is on, so Docker or Podman can pull from the CBWS registry as the machine's
  service account once you install them.
- The root filesystem grows to fill the disk on first boot.
- Machines boot with BIOS. The disk has an EFI partition as well, so the image also boots
  with UEFI.

### Building it yourself

To build the image in your own project, run Packer there. It ends up in the image family
`projects/<project>/families/nixos-<release>`:

```sh
export CBWS_PROJECT=my-project
packer init images/
packer build -var release=2605 images/
```

The build needs Nix on the machine running Packer. It starts an Ubuntu machine, replaces it
with NixOS using [nixos-anywhere](https://github.com/nix-community/nixos-anywhere), takes an
image of the disk and deletes the machine. The disk is imaged before NixOS has ever booted, so
host keys and the machine id are generated per machine.

The configuration on the machine is yours from there. To manage it with your own flake, start
from `image/configuration.nix`. Keep the `/` and `/boot` file systems mounted by label, because
the disk name can differ between machine types.

## CI

| Workflow | When |
|---|---|
| `ci.yml` | Push and pull request: `nix flake check` and the image for each release |
| `update.yml` | Daily: update the package pins |
| `image.yml` | Weekly and by hand: build a new image with Packer, then test it end to end |

The end-to-end test, [`e2e/run.sh`](e2e/run.sh), starts a machine from the new image with a
service account and checks:

- Docker and Podman pull and run a private image from the CBWS registry, both by hand and from
  an `oci-containers` unit, and are refused once the helper is removed.
- sshd accepts the agent's setup for platform logins.
- A line written to the journal arrives in the project's logging service.

The machine is deleted afterwards. To run it yourself you need `cbws`, `nix`, `jq` and `ssh`,
and credentials that can create machines in the test project.

The image workflow authenticates with
[cbws-auth-action](https://github.com/Marlinc/cbws-auth-action) through workload identity
federation, so no CBWS key is stored in GitHub. It uses the repository variables
`CBWS_PROVIDER`, `CBWS_SERVICE_ACCOUNT` and `CBWS_IMAGE_PROJECT`.
