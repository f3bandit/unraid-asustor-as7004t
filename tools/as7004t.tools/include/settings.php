<?php
/* AS7004T Front panel tools: settings and status for the settings page.
 * Copyright (C) 2026 f3bandit. MIT License. */

function as7004t_settings() {
  $plg = '/usr/local/emhttp/plugins/as7004t.tools';
  $cfg = '/boot/config/plugins/as7004t.tools/as7004t.tools.cfg';
  $s = parse_ini_file("$plg/default.cfg") ?: [];
  if (is_file($cfg)) $s = array_merge($s, parse_ini_file($cfg) ?: []);
  return $s;
}

function as7004t_status() {
  $st = ['driver' => false, 'lcd' => false, 'fan' => false, 'rpm' => '-'];
  foreach (glob('/sys/class/hwmon/hwmon*/name') ?: [] as $f) {
    if (trim((string)@file_get_contents($f)) === 'it8728') {
      $st['driver'] = true;
      $rpm = @file_get_contents(dirname($f) . '/fan1_input');
      if ($rpm !== false) $st['rpm'] = trim($rpm);
    }
  }
  exec('pgrep -x openlcmd', $o1, $r1);
  exec('pgrep -f as7004t-fan.sh', $o2, $r2);
  $st['lcd'] = ($r1 === 0);
  $st['fan'] = ($r2 === 0);
  return $st;
}

function as7004t_state($running) {
  return $running ? '<span class="green-text">' . _('running') . '</span>' : '<span class="red-text">' . _('stopped') . '</span>';
}

function as7004t_yesno($name, $s) {
  $v = $s[$name] ?? 'yes';
  return '<select name="' . $name . '">' . mk_option($v, 'yes', _('Yes')) . mk_option($v, 'no', _('No')) . '</select>';
}

function as7004t_number($name, $s, $min, $max) {
  $v = htmlspecialchars($s[$name] ?? '');
  return '<input type="number" name="' . $name . '" min="' . $min . '" max="' . $max . '" value="' . $v . '" class="narrow">';
}
