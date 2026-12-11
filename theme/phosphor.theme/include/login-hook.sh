#!/bin/bash
# Phosphor theme for Unraid: add (apply) or take out (remove) the one line that loads the
# theme on Unraid's login and set-password pages. Those files are in RAM and rebuilt from
# the flash drive at every boot, so this only lasts until the next reboot; the plugin runs
# "apply" again each time it loads.
# Copyright (C) 2026 f3bandit. MIT License.
LINE='<?php @include "/usr/local/emhttp/plugins/phosphor.theme/include/login-head.php"; ?>'
for page in /usr/local/emhttp/plugins/dynamix/include/.login.php /usr/local/emhttp/plugins/dynamix/include/.set-password.php; do
  [ -f "$page" ] || continue
  case "$1" in
    apply)
      grep -qF 'phosphor.theme/include/login-head.php' "$page" && continue
      grep -q '</head>' "$page" || continue
      sed -i "0,/<\/head>/s##$LINE\n</head>#" "$page" ;;
    remove)
      sed -i '\#phosphor.theme/include/login-head.php#d' "$page" ;;
  esac
done
