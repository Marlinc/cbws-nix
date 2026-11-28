#!/usr/bin/env bash
# Registry checks, run as root on the test machine.
set -u
IMG=${IMG:-nl-ein.registry.cbws.cloud/playground/cbws-nix-e2e/busybox:1.37}
pass=0 fail=0
check() { # name expected(0|1) command...
  local name=$1 want=$2; shift 2
  if "$@" >/tmp/out 2>&1; then got=0; else got=1; fi
  if [ "$got" = "$want" ]; then echo "PASS $name"; pass=$((pass+1));
  else echo "FAIL $name (exit $got, wanted $want)"; tail -3 /tmp/out | sed 's/^/     /'; fail=$((fail+1)); fi
}
clean() { podman rmi -f "$IMG" >/dev/null 2>&1; docker rmi -f "$IMG" >/dev/null 2>&1; true; }

check "metadata token for the machine account" 0 curl -fsS -o /dev/null http://169.254.169.254/cbws/core/test/token
check "sshd trusts the platform CA" 0 sh -c "sshd -T | grep -qix 'trustedusercakeys /etc/ssh/cbws/trusted-user-ca-keys'"
check "principals command answers for root" 0 sh -c "/etc/ssh/cbws/agent ssh-principals root | grep -q ':root\$'"
check "oci-containers unit is running" 0 sh -c "systemctl is-active --quiet podman-e2e.service || systemctl is-active --quiet docker-e2e.service"

clean
check "podman pull, private image"      0 podman pull "$IMG"
check "podman run, private image"       0 podman run --rm "$IMG" true
check "docker pull, private image"      0 docker pull "$IMG"
check "docker run, private image"       0 docker run --rm "$IMG" true
check "podman pull, docker.io"          0 podman pull docker.io/library/hello-world:latest
check "docker pull, docker.io"          0 docker pull docker.io/library/hello-world:latest

# Controls: without the helper configuration both runtimes must be refused.
clean
mv /etc/containers/registries.conf.d/50-cbws.conf /root/50-cbws.conf.off
cp /root/.docker/config.json /root/docker-config.off
echo '{}' > /root/.docker/config.json
check "control: podman pull without helper is refused" 1 podman pull "$IMG"
check "control: docker pull without helper is refused" 1 docker pull "$IMG"
mv /root/50-cbws.conf.off /etc/containers/registries.conf.d/50-cbws.conf
mv /root/docker-config.off /root/.docker/config.json

echo "result: $pass passed, $fail failed"
[ "$fail" = 0 ]
