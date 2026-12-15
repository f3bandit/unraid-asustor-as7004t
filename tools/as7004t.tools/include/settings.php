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

function as7004t_cpu() {
  $d = '/sys/devices/system/cpu';
  $c = ['max' => '-', 'turbo' => '-', 'watts' => '-', 'model' => '-'];
  $m = @file_get_contents("$d/cpu0/cpufreq/scaling_max_freq");
  if ($m !== false) $c['max'] = round(intval($m) / 1000);
  $t = @file_get_contents("$d/intel_pstate/no_turbo");
  if ($t !== false) $c['turbo'] = trim($t) === '1' ? _('off') : _('on');
  if (preg_match('/^model name\s*:\s*(.+)$/m', (string)@file_get_contents('/proc/cpuinfo'), $mm)) $c['model'] = trim($mm[1]);
  $e = '/sys/class/powercap/intel-rapl:0/energy_uj';
  $e1 = @file_get_contents($e);
  if ($e1 !== false) {
    usleep(250000);
    $e2 = @file_get_contents($e);
    if ($e2 !== false && intval($e2) >= intval($e1)) $c['watts'] = round((intval($e2) - intval($e1)) / 250000, 1);
  }
  return $c;
}

/* CPU vulnerability mitigations: on in the running kernel? Does the configured setting differ
 * (reboot pending)? Is there a boot configuration the setting can be written to? */
function as7004t_mitigations($s) {
  $running = !preg_match('/(^|\s)mitigations=off(\s|$)/', (string)@file_get_contents('/proc/cmdline'));
  $want_on = ($s['CPU_MITIGATIONS'] ?? 'on') !== 'off';
  return ['running' => $running, 'pending' => $running !== $want_on,
          'bootcfg' => is_file('/boot/grub/grub.cfg') || is_file('/boot/syslinux/syslinux.cfg')];
}