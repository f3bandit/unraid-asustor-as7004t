<?php
/* Phosphor theme for Unraid: settings and on/off state.
 * Copyright (C) 2026 f3bandit. MIT License. */

function phosphor_theme_state() {
  $dir  = '/boot/config/plugins/phosphor.theme';
  $cfg  = @parse_ini_file("$dir/phosphor.theme.cfg") ?: [];
  $ver  = (@parse_ini_file('/etc/unraid-version') ?: [])['version'] ?? '';
  $accents  = ['amber'=>0xffb347, 'red'=>0xff6b5e, 'green'=>0x5cf08a, 'blue'=>0x6cb6ff, 'purple'=>0xc792ff];
  $textures = ['hex', 'hexbold', 'honeycomb', 'none'];
  $accent  = $cfg['ACCENT'] ?? 'amber';
  $texture = $cfg['TEXTURE'] ?? 'hex';
  if (!isset($accents[$accent])) $accent = 'amber';
  if (!in_array($texture, $textures, true)) $texture = 'hex';
  $enabled  = ($cfg['ENABLED'] ?? 'yes') === 'yes';
  $killed   = is_file("$dir/DISABLE");
  $approved = $cfg['APPROVED'] ?? '';
  $paused   = $approved !== $ver;
  return [
    'version' => $ver, 'approved' => $approved, 'accent' => $accent, 'texture' => $texture,
    'enabled' => $enabled, 'killed' => $killed, 'paused' => $paused,
    'active'  => $enabled && !$killed && !$paused,
    'acc' => $accents[$accent], 'accents' => $accents, 'textures' => $textures,
  ];
}

/* a mixed into b by t (0..1), as Phosphor's lv_color_mix does */
function phosphor_theme_mix($a, $b, $t) {
  $o = 0;
  foreach ([16, 8, 0] as $s) {
    $x = ($a >> $s) & 255; $y = ($b >> $s) & 255;
    $o |= ((int)round($y + ($x - $y) * $t)) << $s;
  }
  return sprintf('#%06x', $o);
}

/* "H S% L%", the form Unraid's newer components (shadcn style) take their colours in */
function phosphor_theme_hsl($c) {
  $r = (($c >> 16) & 255) / 255; $g = (($c >> 8) & 255) / 255; $b = ($c & 255) / 255;
  $max = max($r, $g, $b); $min = min($r, $g, $b); $l = ($max + $min) / 2; $d = $max - $min;
  $h = 0; $s = 0;
  if ($d > 0) {
    $s = $d / (1 - abs(2 * $l - 1));
    if ($max == $r)      $h = 60 * fmod((($g - $b) / $d), 6);
    elseif ($max == $g)  $h = 60 * ((($b - $r) / $d) + 2);
    else                 $h = 60 * ((($r - $g) / $d) + 4);
    if ($h < 0) $h += 360;
  }
  return sprintf('%d %d%% %d%%', round($h), round($s * 100), round($l * 100));
}
