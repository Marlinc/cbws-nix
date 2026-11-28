#!/usr/bin/env bash
# Point both packages at the newest .deb on apt.cbws.cloud. The repository
# only keeps the latest version, so an old pin stops building soon after a
# release.
set -euo pipefail
cd "$(dirname "$0")"

index=$(curl -fsSL http://apt.cbws.cloud/dists/noble/main/binary-amd64/Packages)

for pkg in cbws-cli cbws-compute-agent; do
  entry=$(awk -v p="$pkg" '$1=="Package:"{keep=($2==p)} keep' <<<"$index")
  version=$(awk '$1=="Version:"{print $2}' <<<"$entry" | sort -V | tail -1)
  sha=$(awk -v v="$version" '$1=="Version:"{cur=$2} $1=="SHA256:" && cur==v{print $2}' <<<"$entry")
  hash=$(nix hash convert --hash-algo sha256 --to sri "$sha")

  sed -i -E \
    -e "s|^(  version = )\"[^\"]*\";|\1\"$version\";|" \
    -e "s|^(    hash = )\"[^\"]*\";|\1\"$hash\";|" \
    "$pkg.nix"
  echo "$pkg $version"
done
