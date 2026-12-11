#!/bin/bash
# ASUSTOR AS7004T hardware setup for Unraid. Run once as root on the NAS after
# Unraid is installed; it is safe to run again (it updates, never duplicates).
#
#   fans    asustor platform drivers plugin (patched it87) + Dynamix Auto Fan
#   LCD     openlcmd on /dev/ttyS1: status pages, buttons, Shutdown/Restart
#   LED     HDD LED shows array state and disk activity (inside openlcmd)
#   console HDMI console never blanks (consoleblank=0)
#   boot    UEFI boot entry for internal boot + startup.nsh fallback
#   DOM     hides the ADM USB DOM from Unraid (also disable it in the BIOS)
#   icon    AS7004T case icon on the Dashboard
#
# Usage: bash as7004t-setup.sh [--dry-run] [--force] [--skip-boot] [--no-icon]
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
DRY=0; FORCE=0; SKIP_BOOT=0; ICON=1
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    --skip-boot) SKIP_BOOT=1 ;;
    --no-icon) ICON=0 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "unknown option $a" >&2; exit 2 ;;
  esac
done

PFD_PLG="https://raw.githubusercontent.com/Terebi42/unraid-asustor-pfd/main/unraid-asustorpfd.plg"
AUTOFAN_PLG="https://raw.githubusercontent.com/unraid/dynamix/master/unRAIDv6/dynamix.system.autofan.plg"
DOM_ID="125f:601a"             # ADATA USB DOM that holds ADM
GO=/boot/config/go
LCD_DIR=/boot/config/plugins/openlcmd
AUTOFAN_CFG=/boot/config/plugins/dynamix.system.autofan/dynamix.system.autofan.cfg
MARK_PRE="# >>> AS7004T (before emhttp) - managed by as7004t-setup.sh"
MARK_POST="# >>> AS7004T - managed by as7004t-setup.sh"
MARK_END="# <<< AS7004T"

say()  { echo "==> $*"; }
warn() { echo "warning: $*" >&2; }
run()  { if [[ $DRY -eq 1 ]]; then echo "   [dry-run] $*"; else "$@"; fi; }
write_file() {  # write_file <path> (content on stdin)
  if [[ $DRY -eq 1 ]]; then
    echo "   [dry-run] write $1"
    if [[ -f "$1" ]]; then diff -u "$1" - | sed -n '3,$p' | sed 's/^/     /' || true; else cat >/dev/null; fi
  else
    cat > "$1"
  fi
}
backup() { [[ -f "$1" && ! -f "$1.pre-as7004t" && $DRY -eq 0 ]] && cp "$1" "$1.pre-as7004t" || true; }

# --- checks --------------------------------------------------------------------
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }
[[ -f /etc/unraid-version ]] || { echo "this is not Unraid" >&2; exit 1; }
board=$(cat /sys/class/dmi/id/board_name 2>/dev/null || true)
product=$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)
if [[ "$board" != "Flathead Creek" && $FORCE -eq 0 ]]; then
  echo "This board reports '$product' / '$board', not the AS7004T's 'Shark Bay Platform' / 'Flathead Creek'." >&2
  echo "Re-run with --force if you are sure." >&2
  exit 1
fi
for f in openlcmd start.sh startup.nsh; do
  [[ -f "$HERE/files/$f" ]] || { echo "missing $HERE/files/$f" >&2; exit 1; }
done
say "Unraid $(sed -n 's/version="\(.*\)"/\1/p' /etc/unraid-version) on $product / $board"
[[ $DRY -eq 1 ]] && say "dry run: nothing will be changed"

# --- 1. plugins (fan driver + auto fan) ------------------------------------------
install_plugin() {  # install_plugin <url> <file name>
  if [[ -f "/boot/config/plugins/$2" ]]; then
    say "plugin $2 already installed"
  else
    say "installing plugin $2"
    run plugin install "$1"
  fi
}
install_plugin "$PFD_PLG" unraid-asustorpfd.plg
install_plugin "$AUTOFAN_PLG" dynamix.system.autofan.plg

say "loading asustor_it87"
run modprobe asustor_it87 || warn "asustor_it87 did not load (plugin package for this kernel missing?)"
hwmon=""
for d in /sys/class/hwmon/hwmon*; do
  [[ "$(cat "$d/name" 2>/dev/null)" == it8728 ]] && hwmon="$d"
done
[[ -n "$hwmon" || $DRY -eq 1 ]] || warn "IT8728F sensors not found; fan settings skipped"

# --- 2. LCD daemon -----------------------------------------------------------------
say "installing openlcmd to $LCD_DIR"
run mkdir -p "$LCD_DIR"
run install -m 0755 "$HERE/files/openlcmd" "$LCD_DIR/openlcmd"
run install -m 0755 "$HERE/files/start.sh" "$LCD_DIR/start.sh"

# --- 3. go file ------------------------------------------------------------------------
say "updating $GO"
backup "$GO"
pre_block=$(cat <<EOF
$MARK_PRE
# Fan driver (patched it87). Load before emhttp so Auto Fan finds the sensors.
modprobe asustor_it87
$MARK_END
EOF
)
post_block=$(cat <<EOF
$MARK_POST
# Hide the ADM USB DOM ($DOM_ID) from Unraid. echo 1 > .../authorized brings it back.
for d in /sys/bus/usb/devices/*; do [ -f \$d/idVendor ] && [ "\$(cat \$d/idVendor):\$(cat \$d/idProduct)" = "$DOM_ID" ] && echo 0 > \$d/authorized; done
# Front-panel LCD, buttons and HDD LED
$LCD_DIR/start.sh
# Keep the HDMI console on
setterm --blank 0 --powerdown 0 --term linux > /dev/tty1 < /dev/tty1 2>/dev/null
$MARK_END
EOF
)
new_go=$(awk -v pre="$MARK_PRE" -v post="$MARK_POST" -v end="$MARK_END" -v dom="$DOM_ID" '
  $0==pre || $0==post { skip=1; next }
  skip && $0==end { skip=0; next }
  skip { next }
  # lines an older manual setup may have added
  $0 ~ /^modprobe asustor_it87$/ { next }
  index($0, "plugins/openlcmd/start.sh") { next }
  index($0, "setterm --blank 0") { next }
  index($0, dom) && index($0, "authorized") { next }
  /^# (Front-panel LCD|Keep the HDMI console on|Asustor AS7004T fan control|Hide ADM DOM)/ { next }
  { print }' "$GO")
emhttp_line=$(grep -n -m1 '/usr/local/sbin/emhttp' <<<"$new_go" | cut -d: -f1 || true)
if [[ -z "$emhttp_line" ]]; then
  warn "$GO has no emhttp line; adding the blocks at the end"
  out="$new_go"$'\n'"$pre_block"$'\n'"$post_block"
else
  out=$(head -n $((emhttp_line - 1)) <<<"$new_go"; echo "$pre_block"; sed -n "${emhttp_line}p" <<<"$new_go";
        echo "$post_block"; tail -n +$((emhttp_line + 1)) <<<"$new_go")
fi
printf '%s\n' "$out" | cat -s | write_file "$GO"

# --- 4. Auto Fan ------------------------------------------------------------------------
if [[ -n "$hwmon" ]]; then
  # Fans follow the hard drives only: SSDs run warmer at idle and would keep
  # the fans cycling. The license stick is skipped by Auto Fan itself.
  ssds=$(lsblk -dno NAME,ROTA,TYPE,TRAN | awk '$1 ~ /^(sd|nvme)/ && $3=="disk" && $2==0 && $4!="usb" {print $1}' | paste -sd, -)
  say "Auto Fan on $hwmon/pwm1 (excluding SSDs: ${ssds:-none})"
  backup "$AUTOFAN_CFG"
  run mkdir -p "$(dirname "$AUTOFAN_CFG")"
  opts="-c $hwmon/pwm1 -f $hwmon/fan1_input -l 60 -t 35 -T 45 -m 2"
  [[ -n "$ssds" ]] && opts="$opts -e $ssds"
  write_file "$AUTOFAN_CFG" <<EOF
service="1"
controller="$hwmon/pwm1"
fan="$hwmon/fan1_input"
pwm="60"
low="35"
high="45"
interval="2"
exclude="$ssds"
options="$opts"
EOF
  rc=/usr/local/emhttp/plugins/dynamix.system.autofan/scripts/rc.autofan
  if [[ -x $rc ]]; then run "$rc" stop >/dev/null || true; run "$rc" start; fi
fi

# --- 5. HDMI console: consoleblank=0 -------------------------------------------------
for cfg in /boot/grub/grub.cfg /boot/syslinux/syslinux.cfg; do
  [[ -f "$cfg" ]] || continue
  if grep -q 'consoleblank=0' "$cfg"; then
    say "$cfg already has consoleblank=0"
  else
    say "adding consoleblank=0 to the default entry in $cfg"
    backup "$cfg"
    if [[ $cfg == *grub.cfg ]]; then
      # first "linux" line = the default "Unraid OS" entry
      run sed -i '0,/^\s*linux\s/{s#^\(\s*linux\s\+\S\+\)#\1 consoleblank=0#}' "$cfg"
    else
      run sed -i '0,/^\s*append\s/{s#^\(\s*append\)#\1 consoleblank=0#}' "$cfg"
    fi
  fi
done

# --- 6. Internal boot: UEFI entry + startup.nsh fallback -----------------------------
if [[ $SKIP_BOOT -eq 0 ]]; then
  esp=$(blkid -t LABEL=EFI -o device 2>/dev/null | while read -r dev; do
    disk=/dev/$(lsblk -no PKNAME "$dev" | head -1)
    [[ "$(lsblk -dno TRAN "$disk")" != usb ]] && echo "$dev"; done | head -1)
  if [[ -z "$esp" ]]; then
    say "no internal EFI partition (flash boot?): boot entry skipped"
  else
    m=$(mktemp -d)
    if [[ $DRY -eq 1 ]]; then mount -o ro "$esp" "$m"; else mount "$esp" "$m"; fi
    if [[ -f "$m/grub_version" && -f "$m/EFI/BOOT/BOOTX64.EFI" ]]; then
      say "internal boot on $esp: writing startup.nsh fallback"
      if [[ $DRY -eq 1 ]]; then echo "   [dry-run] write $m/startup.nsh"; else cp "$HERE/files/startup.nsh" "$m/startup.nsh"; fi
      disk=/dev/$(lsblk -no PKNAME "$esp" | head -1)
      part=$(cat "/sys/class/block/$(basename "$esp")/partition")
      partuuid=$(blkid -s PARTUUID -o value "$esp")
      if efibootmgr -v 2>/dev/null | grep -qi "$partuuid"; then
        say "UEFI boot entry for $esp already exists"
      else
        say "adding UEFI boot entry 'Unraid (internal)' for $disk partition $part"
        run efibootmgr -q -c -d "$disk" -p "$part" -L "Unraid (internal)" -l '\EFI\BOOT\BOOTX64.EFI'
      fi
      if [[ $DRY -eq 0 ]]; then
        num=$(efibootmgr -v | grep -i "$partuuid" | head -1 | sed -E 's/^Boot([0-9A-Fa-f]{4}).*/\1/')
        order=$(efibootmgr | sed -n 's/^BootOrder: //p')
        if [[ -n "$num" && "${order%%,*}" != "$num" ]]; then
          rest=$(tr ',' '\n' <<<"$order" | grep -vix "$num" | paste -sd, -)
          efibootmgr -q -o "$num${rest:+,$rest}"
          say "boot order: $num first"
        fi
      fi
    else
      say "$esp is not an Unraid internal boot partition: boot entry skipped"
    fi
    umount "$m"; rmdir "$m"
  fi
fi

# --- 7. Dashboard icon -------------------------------------------------------------------
if [[ $ICON -eq 1 && -f "$HERE/files/case-model.png" ]]; then
  say "installing the AS7004T case icon"
  run mkdir -p /boot/config/plugins/dynamix
  run install -m 0644 "$HERE/files/case-model.png" /boot/config/plugins/dynamix/case-model.png
  printf 'case-model.png' | write_file /boot/config/plugins/dynamix/case-model.cfg
fi

# --- 8. start the LCD now -------------------------------------------------------------
say "starting openlcmd"
if [[ $DRY -eq 0 ]]; then setsid "$LCD_DIR/start.sh" >/dev/null 2>&1 < /dev/null & fi

cat <<EOF

Done. Still to do by hand (see the README):
  - BIOS: Advanced > South Bridge > SB USB Config > USB Per-Port Disable Control:
    disable USB Port #2 to hide the ADM DOM for good.
  - Reboot once so consoleblank=0 and the go file take effect.
EOF
