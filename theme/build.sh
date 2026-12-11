#!/bin/bash
# Build the Phosphor theme plugin package (phosphor.theme-<version>.txz) from theme/phosphor.theme.
# Usage: theme/build.sh [output-dir]      (version is read from theme/phosphor.theme.plg)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-"$here/dist"}
ver=$(sed -n 's/^<!ENTITY version *"\([^"]*\)">/\1/p' "$here/phosphor.theme.plg")
[ -n "$ver" ] || { echo "no version in phosphor.theme.plg" >&2; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/usr/local/emhttp/plugins" "$out"
cp -r "$here/phosphor.theme" "$tmp/usr/local/emhttp/plugins/"
find "$tmp" -type d -exec chmod 755 {} +
find "$tmp" -type f -exec chmod 644 {} +
tar --owner=0 --group=0 --numeric-owner --sort=name --mtime="@0" -C "$tmp" -cJf "$out/phosphor.theme-$ver.txz" usr
( cd "$out" && sha256sum "phosphor.theme-$ver.txz" | tee "phosphor.theme-$ver.txz.sha256" )
