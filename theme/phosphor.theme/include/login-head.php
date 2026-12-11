<?php
/* Phosphor theme for Unraid: the login and set-password pages.
 * Unraid serves nothing under /plugins before you log in, so the styles, the background
 * tile and the fonts are written into the page itself. Included from one line that
 * include/login-hook.sh adds to Unraid's .login.php and .set-password.php (they live in
 * RAM and are rebuilt every boot; the plugin adds the line again when it loads).
 * Off whenever the theme is (Settings switch, DISABLE file, paused after an Unraid update).
 * Approach learned from Tunefish's Aurora Theme.
 * Copyright (C) 2026 f3bandit. MIT License. */
$ph_dir = '/usr/local/emhttp/plugins/phosphor.theme';
if (!is_file("$ph_dir/include/state.php")) return;
require_once "$ph_dir/include/state.php";
$ph = phosphor_theme_state();
if (!$ph['active']) return;

$ph_acc = sprintf('#%06x', $ph['acc']);
$ph_tex = 'none';
if ($ph['texture'] !== 'none') {
  $svg = @file_get_contents("$ph_dir/images/tex-{$ph['accent']}-{$ph['texture']}.svg");
  if ($svg !== false) $ph_tex = 'url("data:image/svg+xml,' . rawurlencode(trim($svg)) . '")';
}
$ph_font = function ($file, $family, $weight) use ($ph_dir) {
  $data = @file_get_contents("$ph_dir/fonts/$file");
  if ($data === false) return '';
  return "@font-face{font-family:\"$family\";src:url(data:font/woff2;base64," . base64_encode($data) . ") format(\"woff2\");font-weight:$weight;font-display:swap}\n";
};
$ph_css = @file_get_contents("$ph_dir/styles/login.css");
if ($ph_css === false) return;
echo "<style id=\"phosphor-theme-login\">\n",
  $ph_font('inter-Regular.woff2', 'Phosphor Inter', 400),
  $ph_font('inter-SemiBold.woff2', 'Phosphor Inter', '600 700'),
  $ph_font('dejavu-sans-mono.woff2', 'Phosphor Mono', 400),
  ":root{--ph-acc:$ph_acc;--ph-on:", phosphor_theme_mix($ph['acc'], 0x141416, 0.20),
  ";--ph-tex:$ph_tex}\n",
  $ph_css, "\n</style>\n";
