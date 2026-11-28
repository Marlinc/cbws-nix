packer {
  required_plugins {
    cbws = {
      version = ">= 0.1.1"
      source  = "github.com/marlinc/cbws"
    }
  }
}

variable "project" {
  type    = string
  default = env("CBWS_PROJECT")
}

variable "machine_type" {
  type    = string
  default = "zones/nl-ein-1/types/c1.1"
}

variable "release" {
  type    = string
  default = "2605"
}

variable "flake" {
  type        = string
  default     = ""
  description = "Flake output to install. Defaults to .#image-<release>."
}

locals {
  flake = var.flake != "" ? var.flake : ".#image-${var.release}"
}

source "cbws-machine" "nixos" {
  project      = var.project
  machine_type = var.machine_type
  source_image = "projects/undercloud/families/ubuntu-2404-lts"
  ssh_username = "ubuntu"

  image_name    = "nixos-${var.release}-{{timestamp}}"
  image_family  = "projects/${var.project}/families/nixos-${var.release}"
  image_timeout = "30m"
}

build {
  sources = ["source.cbws-machine.nixos"]

  # Install over the running Ubuntu with nixos-anywhere, but don't reboot:
  # the image is taken from a disk that has never booted, so host keys and
  # the machine id are generated per machine.
  provisioner "shell-local" {
    env = {
      HOST    = build.Host
      SSH_KEY = build.SSHPrivateKey
      FLAKE   = local.flake
    }
    inline = [
      "set -eu",
      "key=$(mktemp)",
      "trap 'rm -f $key' EXIT",
      "printf '%s\\n' \"$SSH_KEY\" > $key",
      "nix run github:nix-community/nixos-anywhere -- --flake \"$FLAKE\" --target-host \"ubuntu@$HOST\" -i $key --phases kexec,disko,install",
      # nixos-anywhere leaves the keys it installed with in root's
      # authorized_keys; cloud-init writes the machine's own keys on boot.
      "ssh -i $key -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@$HOST 'mountpoint -q /mnt || mount /dev/disk/by-label/nixos /mnt; rm -f /mnt/root/.ssh/authorized_keys; sync'",
    ]
  }
}
