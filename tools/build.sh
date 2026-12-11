#!/bin/bash
# Build the AS7004T Front panel tools plugin package (as7004t.tools-<version>.txz):
# openlcmd (built by openlcmd/build.sh from mafredri/lcm plus openlcmd.patch) and tools/as7004t.tools.
# Usage: tools/build.sh [output-dir]      (needs git and Go; version is read from as7004t.tools.plg)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=$(mkdir -p "${1:-$here/../dist}" && cd "${1:-$here/../dist}" && pwd)
ver=$(sed -n 's/^<!ENTITY version *"\([^"]*\)">/\1/p' "$here/as7004t.tools.plg")
[ -n "$ver" ] || { echo "no version in as7004t.tools.plg" >&2; exit 1; }
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
dst="$tmp/usr/local/emhttp/plugins/as7004t.tools"
mkdir -p "$(dirname "$dst")"
cp -r "$here/as7004t.tools" "$dst"
mkdir -p "$dst/bin"
"$here/../openlcmd/build.sh" "$dst/bin" >/dev/null
find "$tmp" -type d -exec chmod 755 {} +
find "$tmp" -type f -exec chmod 644 {} +
chmod 755 "$dst/bin/openlcmd" "$dst/scripts/rc.as7004t" "$dst/scripts/as7004t-fan.sh"
tar --owner=0 --group=0 --numeric-owner --sort=name --mtime="@0" -C "$tmp" -cJf "$out/as7004t.tools-$ver.txz" usr
( cd "$out" && sha256sum "as7004t.tools-$ver.txz" | tee "as7004t.tools-$ver.txz.sha256" )
