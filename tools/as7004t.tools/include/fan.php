<?php
/* AS7004T Front panel tools: live fan, temperature and CPU cap readings for the Dashboard tile (JSON).
 * Copyright (C) 2026 f3bandit. MIT License. */
header('Content-Type: application/json');
header('Cache-Control: no-store');

function rd($f) { $v = @file_get_contents($f); return $v === false ? null : trim($v); }

$out = ['driver' => false, 'rpm' => null, 'pwm' => null, 'pct' => null, 'cpu_t' => null, 'hdd_t' => null,
        'curve' => false, 'cap' => null, 'max_mhz' => null, 'turbo' => null, 'watts' => null, 'conflict' => '',
        'alerts' => [], 'last_reset' => null];

foreach (glob('/sys/class/hwmon/hwmon*/name') ?: [] as $n) {
  $name = rd($n); $d = dirname($n);
  if ($name === 'it8728') {
    $out['driver'] = true;
    $rpm = rd("$d/fan1_input"); $pwm = rd("$d/pwm1");
    if (is_numeric($rpm)) $out['rpm'] = (int)$rpm;
    if (is_numeric($pwm)) { $out['pwm'] = (int)$pwm; $out['pct'] = (int)round($pwm * 100 / 255); }
  } elseif ($name === 'coretemp') {
    $t = rd("$d/temp1_input");
    if (is_numeric($t)) $out['cpu_t'] = (int)round($t / 1000);
  }
}

// hottest spinning drive, from Unraid's own readings (never wakes a sleeping drive)
$disks = @parse_ini_file('/var/local/emhttp/disks.ini', true) ?: [];
$max = null;
foreach ($disks as $disk) {
  $dev = $disk['device'] ?? ''; $t = $disk['temp'] ?? '*';
  if ($dev === '' || !is_numeric($t)) continue;
  if (rd("/sys/block/$dev/queue/rotational") !== '1') continue;
  if ($max === null || $t > $max) $max = (int)$t;
}
$out['hdd_t'] = $max;

exec('pgrep -f "[a]s7004t-fan.sh"', $o, $r); $out['curve'] = ($r === 0);
exec('pgrep -f "[a]s7004t-fanmeasure.sh"', $om, $rm); $out['measuring'] = ($rm === 0);

// other fan controllers that would fight the curve
exec('pgrep -f "[d]ynamix.system.autofan|[/]autofan"', $o2, $r2);
if ($r2 === 0) $out['conflict'] = 'Dynamix Auto Fan';

$cfg = @parse_ini_file('/usr/local/emhttp/plugins/as7004t.tools/default.cfg') ?: [];
if (is_file('/boot/config/plugins/as7004t.tools/as7004t.tools.cfg'))
  $cfg = array_merge($cfg, @parse_ini_file('/boot/config/plugins/as7004t.tools/as7004t.tools.cfg') ?: []);
$out['cap'] = (($cfg['CPU_CAP'] ?? 'yes') === 'yes');
$m = rd('/sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq');
if (is_numeric($m)) $out['max_mhz'] = (int)round($m / 1000);
$nt = rd('/sys/devices/system/cpu/intel_pstate/no_turbo');
if ($nt !== null) $out['turbo'] = ($nt !== '1');
$e = '/sys/class/powercap/intel-rapl:0/energy_uj';
$e1 = rd($e);
if (is_numeric($e1)) {
  usleep(250000);
  $e2 = rd($e);
  if (is_numeric($e2) && $e2 >= $e1) $out['watts'] = round(($e2 - $e1) / 250000, 1);
}
// open alerts (not cleared on the settings page) and the last reset, from the alert log
$out['alerts'] = []; $out['last_reset'] = null;
foreach (@file('/boot/config/plugins/as7004t.tools/alerts.log', FILE_IGNORE_NEW_LINES) ?: [] as $l) {
  $c = explode('|', $l, 10);
  if (count($c) < 10) continue;
  if ($c[5] === '') $out['alerts'][] = trim("$c[6] $c[7]") . ($c[4] === '' ? '' : ' (ended)');
  if ($c[1] === 'reset') $out['last_reset'] = ['boot' => $c[3], 'cleared' => $c[5] !== ''];
}echo json_encode($out);