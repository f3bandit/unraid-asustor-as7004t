<?php
/* AS7004T Front panel tools: actions and status for the settings page (JSON).
 * GET:  act=measure_status | captest_status | alerts | reset_log&file=...
 * POST: act=measure | captest_start (start, step, secs, ok=1) | captest_cancel | beep_test | alert_clear (id or all)
 * POSTs carry the webGUI's csrf_token, checked by Unraid before this runs.
 * Copyright (C) 2026 f3bandit. MIT License. */
header('Content-Type: application/json');
header('Cache-Control: no-store');

$plg   = '/usr/local/emhttp/plugins/as7004t.tools';
$flash = '/boot/config/plugins/as7004t.tools';
$tmp   = '/tmp/as7004t';

function out($a) { echo json_encode($a); exit; }
function running($pat) { exec('pgrep -f ' . escapeshellarg($pat), $o, $r); return $r === 0; }
function bg($cmd) { exec('setsid ' . $cmd . ' >/dev/null 2>&1 </dev/null &'); }

$post = $_SERVER['REQUEST_METHOD'] === 'POST';
$act  = $post ? ($_POST['act'] ?? '') : ($_GET['act'] ?? '');

switch ($act) {
case 'measure_status':
  $f = is_file("$tmp/fanmeasure.json") ? "$tmp/fanmeasure.json" : "$flash/fanmeasure.json";
  $j = is_file($f) ? json_decode((string)@file_get_contents($f), true) : null;
  out(['running' => running('[a]s7004t-fanmeasure.sh'), 'result' => $j]);

case 'measure':
  if (!$post) out(['error' => 'POST only']);
  if (running('[a]s7004t-fanmeasure.sh')) out(['error' => 'already measuring']);
  if (running('[a]s7004t-captest.sh')) out(['error' => 'the CPU cap test is running']);
  @mkdir($tmp, 0755, true); @unlink("$tmp/fanmeasure.json");
  bg("$plg/scripts/as7004t-fanmeasure.sh");
  out(['ok' => true]);

case 'captest_status':
  $s = [];
  foreach (@file("$flash/captest/state", FILE_IGNORE_NEW_LINES) ?: [] as $l) {
    [$k, $v] = array_pad(explode('=', $l, 2), 2, '');
    $s[$k] = $v;
  }
  $log = @file("$flash/captest/log", FILE_IGNORE_NEW_LINES) ?: [];
  exec('command -v python3 >/dev/null && python3 -m pip --version >/dev/null 2>&1', $po, $pr);
  out(['running' => running('[a]s7004t-captest.sh start'), 'state' => $s, 'log' => array_slice($log, -25), 'python' => ($pr === 0)]);

case 'captest_start':
  if (!$post) out(['error' => 'POST only']);
  if (($_POST['ok'] ?? '') !== '1') out(['error' => 'confirm first']);
  if (running('[a]s7004t-captest.sh start')) out(['error' => 'a test is already running']);
  if (running('[a]s7004t-fanmeasure.sh')) out(['error' => 'the fan measurement is running']);
  $start = max(800, min(4000, intval($_POST['start'] ?? 2600)));
  $step  = max(100, min(500, intval($_POST['step'] ?? 200)));
  $secs  = max(60, min(1800, intval($_POST['secs'] ?? 120)));
  bg("$plg/scripts/as7004t-captest.sh start $start $step $secs");
  out(['ok' => true]);

case 'captest_cancel':
  if (!$post) out(['error' => 'POST only']);
  exec("$plg/scripts/as7004t-captest.sh cancel");
  out(['ok' => true]);

case 'alerts':
  // the alert log, newest first; open = not cleared yet
  $rows = [];
  foreach (array_reverse(@file("$flash/alerts.log", FILE_IGNORE_NEW_LINES) ?: []) as $l) {
    $c = explode('|', $l, 10);
    if (count($c) < 10) continue;
    $rows[] = ['id' => $c[0], 'key' => $c[1], 'severity' => $c[2], 'raised' => $c[3], 'resolved' => $c[4],
               'cleared' => $c[5], 'lcd' => trim("$c[6] $c[7]"), 'file' => $c[8], 'message' => $c[9]];
  }
  out(['rows' => array_slice($rows, 0, 200), 'mirror' => is_file('/boot/logs/syslog-previous') || is_file('/boot/logs/syslog')]);
case 'reset_log':
  $file = basename($_GET['file'] ?? '');
  if (!preg_match('/^reset-\d{8}-\d{6}\.log$/', $file) || !is_file("$flash/resets/$file")) out(['error' => 'not found']);
  out(['text' => (string)@file_get_contents("$flash/resets/$file")]);

case 'beep_test':
  if (!$post) out(['error' => 'POST only']);
  exec("$plg/bin/openlcmd -beep reset 2>&1", $bo, $br);
  out($br === 0 ? ['ok' => true] : ['error' => trim(implode(' ', $bo)) ?: 'beep failed']);

case 'alert_clear':
  if (!$post) out(['error' => 'POST only']);
  $id = $_POST['id'] ?? '';
  if ($id !== 'all' && !ctype_digit($id)) out(['error' => 'bad id']);
  exec("$plg/scripts/as7004t-alert.sh clear " . escapeshellarg($id), $co, $cr);
  out($cr === 0 ? ['ok' => true] : ['error' => 'could not clear']);}
out(['error' => 'unknown action']);
