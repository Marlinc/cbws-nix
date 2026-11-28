#!/usr/bin/env bash
# Start a machine from the image, check registry auth with both container
# runtimes and that the agent ships the journal to the logging service.
#
# Needs: cbws, nix and ssh on PATH, and credentials that can create machines
# in $PROJECT and act as $MACHINE_SA.
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT=${PROJECT:-playground}
RELEASE=${RELEASE:-2605}
IMAGE=${IMAGE:-projects/nixos-images/families/nixos-$RELEASE}
MACHINE_SA=${MACHINE_SA:-cbws-nix-e2e-machine@playground.iam-sa.cbws.xyz}
MACHINE_TYPE=${MACHINE_TYPE:-zones/nl-ein-1/types/g4.1}
NAME=${NAME:-cbws-nix-e2e-$(date +%s)}

work=$(mktemp -d)
cleanup() {
  cbws -p "$PROJECT" compute machines delete "$NAME" || true
  rm -rf "$work"
}
trap cleanup EXIT

ssh-keygen -q -t ed25519 -N '' -C cbws-nix-e2e -f "$work/key"
opts=(-o IdentitiesOnly=yes -o IdentityAgent=none -i "$work/key"
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR)

echo "::group::Create $NAME from $IMAGE"
cbws -p "$PROJECT" compute machines create "$NAME" "$MACHINE_TYPE" \
  --image "$IMAGE" --service-account "$MACHINE_SA" --ssh-key "$work/key.pub"
host=$(cbws -p "$PROJECT" compute machines list -f json |
  jq -r --arg n "projects/$PROJECT/machines/$NAME" '.[] | select(.name == $n) | .address')
[ -n "$host" ] || { echo "no address for $NAME"; exit 1; }
for _ in $(seq 60); do
  ssh -n "${opts[@]}" -o ConnectTimeout=5 "root@$host" true 2>/dev/null && break
  sleep 5
done
ssh -n "${opts[@]}" "root@$host" true
echo "::endgroup::"

for backend in podman docker; do
  echo "::group::Registry with $backend"
  NIX_SSHOPTS="${opts[*]}" nix run nixpkgs#nixos-rebuild -- switch \
    --flake ".#e2e-$backend-$RELEASE" --target-host "root@$host"
  ssh -n "${opts[@]}" "root@$host" \
    "for _ in \$(seq 30); do systemctl is-active --quiet $backend-e2e && break; sleep 2; done; systemctl is-active $backend-e2e"
  ssh "${opts[@]}" "root@$host" bash -s <e2e/machine-test.sh
  echo "::endgroup::"
done

echo "::group::Platform login"
# Machine login is in preview and not in every CLI build. Unknown commands
# still print help, so look for the command's own usage line.
if cbws compute machine login --help 2>&1 | grep -q 'machine login'; then
  user=$(cbws -p "$PROJECT" compute machine login "$NAME" --direct -- id -un)
  [ "$user" = root ] || { echo "login returned '$user', expected root"; exit 1; }
  echo "logged in as $user"
else
  echo "skipped: this cbws CLI has no 'compute machine login'"
fi
echo "::endgroup::"

echo "::group::Machine logs"
marker="cbws-nix-e2e-$NAME-$RANDOM"
ssh -n "${opts[@]}" "root@$host" "logger -t cbws-e2e $marker"
for _ in $(seq 20); do
  cbws -p "$PROJECT" logging logs read compute.cbws.cloud:machine \
    --since 15m --limit 0 -f json >"$work/logs.json"
  if grep -q "$marker" "$work/logs.json"; then
    echo "found $marker in the logging service"
    echo "::endgroup::"
    exit 0
  fi
  sleep 15
done
echo "$marker did not arrive within 5 minutes ($(wc -c <"$work/logs.json") bytes of logs read)"
exit 1
