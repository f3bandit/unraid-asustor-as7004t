#!/bin/bash
# Build an ASUSTOR AS7004T boot stick image from the official Unraid Installer.
#
# The AS7004T's Phoenix SecureCore UEFI hangs in the Installer's GRUB menu
# (blinking cursor, top left). This script keeps the official image and adds a
# way around GRUB: an extra FAT32 partition (label AS7004T) holds copies of the
# Installer's kernel and initrd as EFI\unraid\vmlinuz.efi and EFI\unraid\initrd,
# and a startup.nsh boots them straight from the board's built-in UEFI Shell
# (Linux EFI stub). The official partitions are not changed, apart from the
# small boot scripts added to the root of the EFI partition.
#
# Usage:
#   sudo ./build-installer.sh                    # latest release, online image
#   sudo ./build-installer.sh --version 7.4.0    # a specific release
#   sudo ./build-installer.sh --image unraid-installer-7.4.0-bundled.img.zip
#                                                # patch an image you downloaded
#   options: --out DIR (default ./dist)
#
# Needs (as root): curl, unzip, zip, sha256sum, losetup, mount, blkid,
# sgdisk (gdisk) and mkfs.vfat (dosfstools).
set -euo pipefail

REPO="unraid/bootable-unraid-installer"
VERSION=""
IMAGE=""
OUT="./dist"
# Fallback kernel arguments, used only if the image's grub.cfg can't be read.
DEFAULT_ARGS="root=/dev/ram0 rw rdinit=/init loglevel=7 console=tty0 consoleblank=0 persist_fs=vfat"

die() { echo "error: $*" >&2; exit 1; }
log() { echo "==> $*"; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --image) IMAGE="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac
done

[[ $EUID -eq 0 ]] || die "run as root (needs losetup and mount)"
for c in curl unzip zip sha256sum losetup mount blkid sgdisk mkfs.vfat; do
  command -v "$c" >/dev/null || die "missing $c"
done

mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)
WORK=$(mktemp -d)
LOOP=""
cleanup() {
  for m in "$WORK"/mnt/*; do mountpoint -q "$m" 2>/dev/null && umount "$m"; done
  [[ -n "$LOOP" ]] && losetup -d "$LOOP" 2>/dev/null || true
  rm -rf "$WORK"
}
trap cleanup EXIT

# 1. Get the official image ---------------------------------------------------
if [[ -z "$IMAGE" ]]; then
  if [[ -z "$VERSION" ]]; then
    json=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest")
    VERSION=$(sed -nE 's/.*"tag_name": *"Installer-([^"]+)".*/\1/p' <<<"$json" | head -1)
    [[ -n "$VERSION" ]] || die "could not read the latest release of $REPO"
  fi
  ZIPNAME="unraid-installer-$VERSION-online.img.zip"
  URL="https://github.com/$REPO/releases/download/Installer-$VERSION/$ZIPNAME"
  log "downloading $ZIPNAME"
  curl -fL --retry 3 -o "$WORK/$ZIPNAME" "$URL"
  curl -fsSL -o "$WORK/$ZIPNAME.sha256" "$URL.sha256"
  want=$(awk '{print tolower($1)}' "$WORK/$ZIPNAME.sha256")
  have=$(sha256sum "$WORK/$ZIPNAME" | awk '{print $1}')
  [[ "$want" == "$have" ]] || die "checksum mismatch for $ZIPNAME"
  log "checksum OK ($have)"
  IMAGE="$WORK/$ZIPNAME"
fi

base=$(basename "$IMAGE")
if [[ -z "$VERSION" ]]; then
  VERSION=$(sed -nE 's/^unraid-installer-([0-9][^-]*)-.*/\1/p' <<<"$base")
  [[ -n "$VERSION" ]] || VERSION="custom"
fi
FLAVOR=$(sed -nE 's/.*-(online|bundled)\.img.*/\1/p' <<<"$base")
FLAVOR=${FLAVOR:-custom}

mkdir -p "$WORK/img"
case "$IMAGE" in
  *.zip) unzip -q -o "$IMAGE" -d "$WORK/img" ;;
  *.img) cp "$IMAGE" "$WORK/img/" ;;
  *) die "expected a .img or .img.zip" ;;
esac
IMG=$(find "$WORK/img" -maxdepth 2 -name '*.img' | head -1)
[[ -n "$IMG" ]] || die "no .img inside $base"

# 2. Find the EFI partition and the kernel -----------------------------------
LOOP=$(losetup -fP --show "$IMG")
sleep 1
EFI_MNT=""; KERNEL_MNT=""; i=0
for p in "${LOOP}"p*; do
  [[ -b "$p" ]] || continue
  i=$((i+1)); m="$WORK/mnt/p$i"; mkdir -p "$m"
  mount -o ro "$p" "$m" 2>/dev/null || continue
  [[ -z "$EFI_MNT" && -d "$m/EFI/BOOT" ]] && EFI_MNT="$m"
  [[ -z "$KERNEL_MNT" && -f "$m/boot/vmlinuz" && -f "$m/boot/initrd" ]] && KERNEL_MNT="$m"
done
[[ -n "$EFI_MNT" ]] || die "EFI partition (EFI/BOOT) not found in the image"
[[ -n "$KERNEL_MNT" ]] || die "boot/vmlinuz and boot/initrd not found in the image"
head -c 2 "$KERNEL_MNT/boot/vmlinuz" | grep -q MZ || die "kernel is not an EFI stub (no MZ header)"

# Kernel arguments: take them from the Installer's own grub.cfg so they follow
# upstream changes.
ARGS=""
if [[ -f "$KERNEL_MNT/boot/grub/grub.cfg" ]]; then
  ARGS=$(grep -m1 -E '^\s*linux\s' "$KERNEL_MNT/boot/grub/grub.cfg" |
    sed -E 's/^\s*linux\s+\S+\s*//; s/\s*$//')
fi
ARGS=${ARGS:-$DEFAULT_ARGS}
# Our additions: keep the console on and, for the default entry, use text
# mode (the graphical console is what hung on this board).
ARGS=$(sed -E 's/(^| )(consoleblank|nomodeset)(=[^ ]*)?//g; s/^ +//' <<<"$ARGS")
log "kernel arguments: $ARGS"

# Keep copies of the kernel and initrd, then detach the image.
mkdir -p "$WORK/stub"
cp "$KERNEL_MNT/boot/vmlinuz" "$WORK/stub/vmlinuz.efi"
cp "$KERNEL_MNT/boot/initrd" "$WORK/stub/initrd"
cmp -s "$KERNEL_MNT/boot/vmlinuz" "$WORK/stub/vmlinuz.efi" || die "kernel copy differs"
cmp -s "$KERNEL_MNT/boot/initrd" "$WORK/stub/initrd" || die "initrd copy differs"
for m in "$WORK"/mnt/*; do mountpoint -q "$m" && umount "$m"; done
losetup -d "$LOOP"; LOOP=""

# 3. Add a FAT32 partition with the EFI stub boot files ----------------------
# The official EFI partition is too small for the initrd (128 MB on the online
# image), so the copies go on a partition of their own at the end of the image.
need=$(( $(stat -c %s "$WORK/stub/vmlinuz.efi") + $(stat -c %s "$WORK/stub/initrd") ))
size_mb=$(( need / 1048576 + 64 ))
log "adding a ${size_mb} MiB FAT32 partition (label AS7004T) for the EFI stub files"
truncate -s +"${size_mb}M" "$IMG"
sgdisk -e "$IMG" >/dev/null                      # move the backup GPT to the new end
sgdisk -n 0:0:0 -t 0:0700 -c 0:AS7004T "$IMG" >/dev/null
PART=$(sgdisk -p "$IMG" | awk '$NF=="AS7004T" {print $1}')
[[ -n "$PART" ]] || die "could not add the partition"
LOOP=$(losetup -fP --show "$IMG")
sleep 1
[[ -b "${LOOP}p$PART" ]] || die "new partition ${LOOP}p$PART not found"
mkfs.vfat -F 32 -n AS7004T "${LOOP}p$PART" >/dev/null
STUB_MNT="$WORK/mnt/stub"; mkdir -p "$STUB_MNT"
mount "${LOOP}p$PART" "$STUB_MNT"
mkdir -p "$STUB_MNT/EFI/unraid"
cp "$WORK/stub/vmlinuz.efi" "$WORK/stub/initrd" "$STUB_MNT/EFI/unraid/"
cmp -s "$WORK/stub/vmlinuz.efi" "$STUB_MNT/EFI/unraid/vmlinuz.efi" || die "kernel copy on the stick differs"
cmp -s "$WORK/stub/initrd" "$STUB_MNT/EFI/unraid/initrd" || die "initrd copy on the stick differs"

# The official EFI partition also gets the scripts (a few KB), so the shell
# finds startup.nsh whichever FAT partition it looks at first.
EFI_MNT=""
for p in "${LOOP}"p*; do
  [[ -b "$p" && "$p" != "${LOOP}p$PART" ]] || continue
  m="$WORK/mnt/rw-$(basename "$p")"; mkdir -p "$m"
  mount "$p" "$m" 2>/dev/null || continue
  if [[ -d "$m/EFI/BOOT" ]]; then EFI_MNT="$m"; break; fi
  umount "$m"
done
[[ -n "$EFI_MNT" ]] || die "EFI partition not found after adding the new one"

# UEFI Shell scripts must use CRLF line endings.
nsh() {  # nsh <file> <extra args>
  {
    echo "@echo -off"
    echo "echo AS7004T: starting the Unraid Installer (EFI stub)"
    for n in 0 1 2 3 4 5 6 7 8 9; do
      echo "if exist fs$n:\\EFI\\unraid\\vmlinuz.efi then"
      echo "  fs$n:"
      echo "  cd \\EFI\\unraid"
      echo "  vmlinuz.efi initrd=\\EFI\\unraid\\initrd $ARGS consoleblank=0$2"
      echo "endif"
    done
    echo "echo Unraid Installer not found on fs0..fs9. Run map -r and try again."
  } | sed 's/$/\r/' > "$1"
}
for d in "$STUB_MNT" "$EFI_MNT"; do
  nsh "$d/startup.nsh" " nomodeset"
  nsh "$d/unraid.nsh" " nomodeset"
  nsh "$d/unraid-gfx.nsh" ""
done

sed 's/$/\r/' > "$STUB_MNT/AS7004T-README.txt" <<EOF
ASUSTOR AS7004T boot stick for the Unraid Installer $VERSION ($FLAVOR)

This is the official Unraid Installer image plus this partition, which holds
copies of the Installer's kernel and initrd so the AS7004T can start them
without GRUB. The official partitions are unchanged apart from three small
scripts added to the root of the EFI partition.
  startup.nsh      runs by itself when the UEFI Shell starts
  unraid.nsh       same as startup.nsh (text mode)
  unraid-gfx.nsh   same, without nomodeset (graphical console)

To boot: press F11 at power-on, pick Internal Shell and let startup.nsh run.
To run it by hand at the Shell> prompt: type unraid.nsh
EOF

sync
for m in "$WORK"/mnt/*; do mountpoint -q "$m" && umount "$m"; done
losetup -d "$LOOP"; LOOP=""

# 4. Package -------------------------------------------------------------------
NAME="as7004t-unraid-installer-$VERSION-$FLAVOR"
mv "$IMG" "$WORK/$NAME.img"
(cd "$WORK" && zip -q -9 "$OUT/$NAME.img.zip" "$NAME.img")
(cd "$OUT" && sha256sum "$NAME.img.zip" > "$NAME.img.zip.sha256")
log "built $OUT/$NAME.img.zip"
cat "$OUT/$NAME.img.zip.sha256"
