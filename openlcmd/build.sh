#!/bin/bash
# Build openlcmd for the AS7004T: mafredri/lcm at a pinned commit plus
# openlcmd.patch (status pages, rotation, no display timeout, ASUSTOR-style Info
# menus, System and Display menus, plugin alerts, HDD LED). Output: <out>/openlcmd (static linux/amd64 binary).
#
# Usage: ./build.sh [out-dir]     (needs git and Go)
set -euo pipefail

LCM_REPO="https://github.com/mafredri/lcm"
LCM_COMMIT="10ea6aac6cd3a8903cd35a058a9715dff68e62f4"

here=$(cd "$(dirname "$0")" && pwd)
out=$(mkdir -p "${1:-$here/../dist}" && cd "${1:-$here/../dist}" && pwd)
src=$(mktemp -d)
trap 'rm -rf "$src"' EXIT

git clone -q "$LCM_REPO" "$src/lcm"
git -C "$src/lcm" checkout -q "$LCM_COMMIT"
git -C "$src/lcm" apply --whitespace=nowarn "$here/openlcmd.patch"
(cd "$src/lcm/cmd/openlcmd" &&
  CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags "-s -w" -o "$out/openlcmd" .)
echo "built $out/openlcmd"
sha256sum "$out/openlcmd"
