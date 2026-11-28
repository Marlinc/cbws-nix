# The image plus both container runtimes, for the registry and logging tests.
# The machine runs as a service account that can read the test repository.
backend: {
  virtualisation.docker.enable = true;
  virtualisation.podman.enable = true;

  # Pulled and started by a systemd unit, which has its own PATH.
  virtualisation.oci-containers = {
    inherit backend;
    containers.e2e = {
      image = "nl-ein.registry.cbws.cloud/playground/cbws-nix-e2e/busybox:1.37";
      cmd = ["sleep" "infinity"];
    };
  };

  cbws.computeAgent.machineLogs = true;
}
