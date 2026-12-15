<?php
/* AS7004T Front panel tools: Dashboard tile with the fan speed, the temperatures the fan curve follows
 * and the CPU clock cap. One <tbody> with a header row and a data row, like the built-in tiles, so the
 * dashboard's show/hide arrow folds it. Readings come from include/fan.php every 5 seconds.
 * Copyright (C) 2026 f3bandit. MIT License. */
global $mytiles;

$tr = function_exists('_');
$cfg = @parse_ini_file('/usr/local/emhttp/plugins/as7004t.tools/default.cfg') ?: [];
if (is_file('/boot/config/plugins/as7004t.tools/as7004t.tools.cfg'))
  $cfg = array_merge($cfg, @parse_ini_file('/boot/config/plugins/as7004t.tools/as7004t.tools.cfg') ?: []);
$js_replace = json_encode(($cfg['DASH_REPLACE_AIRFLOW'] ?? 'yes') === 'yes');
// Unraid's built-in fan tile; its title is translated the same way, and its tile id is the md5 of it
$js_airflow = json_encode($tr ? _('Fan Information') : 'Fan Information', JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT);
$t  = function ($s) use ($tr) { return htmlspecialchars($tr ? _($s) : $s, ENT_QUOTES); };
$title    = $t('AS7004T Fan');
$hint     = $t('Fan speed, the temperatures the AS7004T fan curve follows, and the CPU clock cap');
$settings = $t('AS7004T Front Panel Tools settings');
$l_fan    = $t('Fan');
$l_cpu    = $t('CPU temperature');
$l_drives = $t('Hottest drive');
$l_cap    = $t('CPU cap');
$l_reset  = $t('Last reset');
$l_wait   = $t('reading...');
$js_txt = json_encode([
  'nodrv'    => $tr ? _('Fan driver not loaded') : 'Fan driver not loaded',
  'running'  => $tr ? _('Fan curve running') : 'Fan curve running',
  'stopped'  => $tr ? _('Fan curve stopped') : 'Fan curve stopped',
  'on'       => $tr ? _('on') : 'on',
  'off'      => $tr ? _('off') : 'off',
  'turbo'    => $tr ? _('turbo') : 'turbo',
  'conflict' => $tr ? _('is also controlling the fan and will fight the AS7004T fan curve. Turn one of them off.') : 'is also controlling the fan and will fight the AS7004T fan curve. Turn one of them off.',
  'nocurve'  => $tr ? _('The fan curve is not running: the fan stays at its last speed.') : 'The fan curve is not running: the fan stays at its last speed.',
  'none'     => $tr ? _('none recorded') : 'none recorded',
  'measuring'=> $tr ? _('Measuring the fan (Measure my fan): the fan curve is paused until it finishes.') : 'Measuring the fan (Measure my fan): the fan curve is paused until it finishes.',
  'notclear' => $tr ? _('not cleared') : 'not cleared',
], JSON_HEX_TAG | JSON_HEX_AMP | JSON_HEX_APOS | JSON_HEX_QUOT);

$mytiles['as7004t.tools']['column2'] = <<<EOT
<tbody title="$title" id="as7_tile">
<tr><td>
<style>
#as7_tile .as7-row{display:flex;align-items:center;gap:10px;margin:4px 0}
#as7_tile .as7-lab{flex:0 0 26%}
#as7_tile .as7-val{flex:0 0 22%;text-align:right;white-space:nowrap}
#as7_tile .as7-bar{flex:1 1 auto}
#as7_tile .as7-warn{margin-top:6px;color:#e22828;font-weight:bold}
@keyframes as7spin{from{transform:rotate(0)}to{transform:rotate(360deg)}}
#as7_tile .as7-fan{flex:0 0 auto;margin-right:10px;vertical-align:middle}
#as7_tile .as7-rotor{transform-origin:16px 16px;transform-box:view-box}
</style>
<span class="tile-header">
<span class="tile-header-left">
<svg id="as7_icon" class="as7-fan" viewBox="0 0 32 32" width="32" height="32" aria-hidden="true"><g class="as7-rotor" fill="currentColor"><path fill-rule="evenodd" d="M 14.67 31.00 C 13.03 30.79 12.70 30.64 12.70 30.06 C 12.70 29.79 12.86 29.54 13.53 28.74 C 13.98 28.20 14.57 27.43 14.83 27.03 C 15.68 25.75 16.40 23.98 16.40 23.18 C 16.40 22.91 16.38 22.90 15.86 22.90 C 15.56 22.90 15.25 22.88 15.17 22.85 C 15.07 22.81 14.97 22.96 14.82 23.37 C 14.08 25.36 12.14 27.65 10.19 28.81 C 9.26 29.37 8.95 29.35 7.97 28.68 C 6.31 27.53 4.01 25.24 3.84 24.56 C 3.78 24.29 4.02 23.75 4.25 23.67 C 4.33 23.63 4.88 23.56 5.47 23.50 C 7.82 23.27 10.23 22.42 11.28 21.47 L 11.50 21.26 L 10.94 20.69 C 10.39 20.14 10.36 20.12 10.11 20.24 C 8.72 20.95 6.21 21.32 4.35 21.10 C 2.41 20.88 1.74 20.58 1.50 19.86 C 1.13 18.71 0.97 15.52 1.21 13.97 C 1.34 13.12 1.57 12.80 2.06 12.80 C 2.32 12.80 2.55 12.94 3.17 13.47 C 4.72 14.79 6.76 15.93 8.17 16.26 C 8.57 16.36 8.92 16.42 8.94 16.39 C 8.97 16.37 9.02 15.96 9.06 15.49 C 9.12 14.64 9.12 14.63 8.89 14.57 C 8.49 14.47 6.84 13.33 6.14 12.67 C 5.20 11.80 4.27 10.59 3.75 9.59 C 3.06 8.26 3.10 8.10 4.50 6.45 C 5.71 5.02 7.92 3.27 8.50 3.27 C 9.09 3.27 9.16 3.44 9.24 5.12 C 9.32 6.77 9.49 7.96 9.82 9.05 C 10.03 9.78 10.62 11.04 10.80 11.15 C 10.86 11.18 11.16 11.00 11.48 10.74 C 11.79 10.47 12.09 10.23 12.13 10.20 C 12.17 10.16 12.09 9.74 11.95 9.25 C 11.42 7.42 11.41 5.14 11.91 3.18 C 12.21 2.00 12.38 1.63 12.74 1.41 C 13.77 0.78 19.03 0.96 19.80 1.65 C 19.93 1.76 20.00 1.96 20.00 2.18 C 20.00 2.48 19.88 2.65 19.12 3.45 C 17.68 4.95 16.65 6.54 16.16 8.02 C 15.81 9.04 15.82 9.06 16.32 9.08 C 16.56 9.09 16.91 9.13 17.11 9.16 C 17.46 9.21 17.47 9.20 17.79 8.58 C 18.82 6.62 20.82 4.65 22.78 3.66 C 23.74 3.18 24.03 3.19 24.77 3.74 C 25.81 4.53 27.09 5.80 27.87 6.83 C 28.72 7.97 28.93 8.39 28.84 8.76 C 28.73 9.20 28.46 9.27 26.80 9.34 C 24.62 9.42 22.84 9.83 21.48 10.57 C 20.75 10.97 20.75 10.99 21.27 11.62 L 21.74 12.18 L 22.29 11.98 C 23.62 11.53 24.18 11.45 26.15 11.45 C 27.80 11.46 28.17 11.49 28.99 11.69 C 30.63 12.10 30.86 12.53 30.96 15.50 C 31.04 17.53 30.84 19.03 30.45 19.38 C 29.97 19.80 29.80 19.72 28.25 18.38 C 27.43 17.67 26.24 16.92 25.23 16.47 C 24.46 16.13 23.01 15.75 22.90 15.87 C 22.85 15.91 22.80 16.26 22.79 16.63 L 22.77 17.32 L 23.36 17.58 C 24.20 17.95 25.52 18.83 26.26 19.53 C 27.55 20.73 28.90 22.72 28.90 23.41 C 28.90 24.09 27.28 26.05 25.46 27.57 C 24.43 28.43 24.03 28.65 23.66 28.56 C 23.21 28.45 23.11 28.15 23.00 26.63 C 22.87 24.72 22.59 23.46 22.03 22.20 C 21.73 21.53 21.21 20.70 21.09 20.70 C 21.03 20.70 20.77 20.90 20.51 21.15 L 20.02 21.61 L 20.30 22.33 C 20.78 23.56 20.95 24.58 20.95 26.30 C 20.95 28.49 20.57 30.15 19.98 30.54 C 19.41 30.91 16.18 31.19 14.67 31.00 Z M 17.92 21.57 C 18.82 21.22 19.54 20.75 20.21 20.04 C 22.43 17.67 22.39 14.09 20.10 11.81 C 18.97 10.68 17.57 10.10 15.95 10.10 C 14.51 10.10 13.31 10.52 12.29 11.37 C 10.81 12.61 10.08 14.11 10.07 15.95 C 10.06 17.66 10.55 18.84 11.80 20.11 C 12.39 20.72 12.73 20.96 13.40 21.28 C 14.47 21.79 14.99 21.90 16.25 21.86 C 17.02 21.83 17.41 21.76 17.92 21.57 Z M 15.05 20.94 C 14.42 20.79 13.58 20.42 13.09 20.09 C 11.36 18.92 10.54 16.60 11.14 14.59 C 11.79 12.45 13.71 10.99 15.91 10.99 C 16.32 10.99 16.89 11.04 17.16 11.11 C 19.66 11.72 21.37 14.37 20.87 16.85 C 20.57 18.28 19.88 19.36 18.79 20.11 C 17.91 20.70 17.22 20.93 16.15 20.96 C 15.66 20.98 15.16 20.97 15.05 20.94 Z M 17.64 19.67 C 19.17 18.97 20.08 17.42 19.98 15.69 C 19.92 14.71 19.53 13.85 18.79 13.12 C 16.80 11.13 13.54 11.71 12.28 14.27 C 11.97 14.91 11.95 15.01 11.95 16.00 C 11.95 16.97 11.97 17.10 12.25 17.65 C 12.64 18.43 13.49 19.29 14.23 19.64 C 15.28 20.13 16.60 20.14 17.64 19.67 Z"/></g></svg>
<div class="section">
<h3 class="tile-header-main" title="$hint">$title</h3>
<span id="as7_sub">$l_wait</span>
</div>
</span>
<span class="tile-header-right">
<span class="tile-header-right-controls">
<a href="/Settings/AS7004TTools" title="$settings"><i class="fa fa-fw fa-cog control"></i></a>
</span>
</span>
</span>
</td></tr>
<tr><td>
<div class="as7-row"><span class="as7-lab">$l_fan</span><span class="as7-val" id="as7_rpm">-</span>
<span class="as7-bar"><div class="usage-disk"><span id="as7_bar" style="width:0%"></span><span id="as7_pct"></span></div></span></div>
<div class="as7-row"><span class="as7-lab">$l_cpu</span><span class="as7-val" id="as7_cput">-</span></div>
<div class="as7-row"><span class="as7-lab">$l_drives</span><span class="as7-val" id="as7_hddt">-</span></div>
<div class="as7-row"><span class="as7-lab">$l_cap</span><span class="as7-txt" id="as7_cap">-</span></div>
<div class="as7-row"><span class="as7-lab">$l_reset</span><span class="as7-txt" id="as7_reset">-</span></div>
<div class="as7-warn" id="as7_warn" style="display:none"></div>
<script>
(function(){
  var T = $js_txt, url = '/plugins/as7004t.tools/include/fan.php', busy = false;
  function el(id){ return document.getElementById(id); }
  function show(d){
    var deg = ' °C', dot = ' · ';
    if (!d.driver) {
      el('as7_sub').textContent = T.nodrv;
    } else {
      el('as7_rpm').textContent = (d.rpm === null ? '-' : d.rpm + ' rpm');
      el('as7_bar').style.width = (d.pct || 0) + '%';
      el('as7_pct').textContent = (d.pct === null ? '' : d.pct + '%');
      el('as7_sub').textContent = d.curve ? T.running : (d.measuring ? T.measuring.split(':')[0] : T.stopped);
      el('as7_icon').querySelector('.as7-rotor').style.animation = (d.rpm > 0)
        ? 'as7spin ' + Math.max(0.3, Math.min(3, 1500 / d.rpm)).toFixed(2) + 's linear infinite' : 'none';
    }
    el('as7_cput').textContent = (d.cpu_t === null ? '-' : d.cpu_t + deg);
    el('as7_hddt').textContent = (d.hdd_t === null ? '-' : d.hdd_t + deg);
    var cap = d.cap ? T.on : T.off;
    if (d.max_mhz !== null) cap += dot + d.max_mhz + ' MHz';
    if (d.turbo !== null) cap += dot + T.turbo + ' ' + (d.turbo ? T.on : T.off);
    if (d.watts !== null) cap += dot + d.watts + ' W';
    el('as7_cap').textContent = cap;
    var lr = d.last_reset;
    el('as7_reset').textContent = lr ? lr.boot + (lr.cleared ? '' : dot + T.notclear) : T.none;
    var w = (d.alerts || []).map(function(a){ return '⚠ ' + a; });
    if (d.conflict) w.push(d.conflict + ' ' + T.conflict);
    if (d.measuring) w.push(T.measuring);
    else if (d.driver && !d.curve) w.push(T.nocurve);
    var b = el('as7_warn');
    b.style.whiteSpace = 'pre-line';
    b.textContent = w.join('\\n');   // \\n: this is inside a PHP heredoc
    b.style.display = w.length ? '' : 'none';
  }
  function poll(){
    if (busy || document.hidden || !el('as7_tile')) return;
    busy = true;
    fetch(url, {cache:'no-store', credentials:'same-origin'}).then(function(r){ return r.json(); })
      .then(show).catch(function(){}).then(function(){ busy = false; });
  }
  poll(); setInterval(poll, 5000);

  // Close Unraid's built-in Airflow tile (it lists all three IT8728 fan headers; the AS7004T case
  // holds one fan), the same way its own close button does, so Tile Management can bring it back.
  var replace = $js_replace, airflow = $js_airflow, tries = 0;
  function closeAirflow(){
    if (!replace || typeof jQuery === 'undefined' || typeof cookie === 'undefined' || typeof saveCookie !== 'function') return;
    var tb = jQuery('table.dashboard tbody').filter(function(){ return this.id !== 'as7_tile' && this.getAttribute('title') === airflow; });
    if (!tb.length) return;
    var sort = tb.attr('sort');
    if (!sort) { if (++tries < 20) setTimeout(closeAirflow, 500); return; }
    tb.hide(); tb.prev().hide();
    var table = tb.parent();
    if (!table.find('tbody:visible').length) table.parent().hide();
    var inactive = cookie.inactive_content ? cookie.inactive_content.split(';') : [];
    if (inactive.indexOf(sort) < 0) { inactive.push(sort); cookie.inactive_content = inactive.join(';'); saveCookie(); }
  }
  if (document.readyState === 'complete') setTimeout(closeAirflow, 500);
  else window.addEventListener('load', function(){ setTimeout(closeAirflow, 500); });
})();
</script>
</td></tr>
</tbody>
EOT;
