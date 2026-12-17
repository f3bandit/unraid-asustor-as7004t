#!/bin/bash
# AS7004T Front panel tools: shared helpers (settings, notifications, LCD alerts).
# Copyright (C) 2026 f3bandit. MIT License.
AS7_PLG=/usr/local/emhttp/plugins/as7004t.tools
AS7_CFG=/boot/config/plugins/as7004t.tools/as7004t.tools.cfg
AS7_FLASH=/boot/config/plugins/as7004t.tools
AS7_TMP=/tmp/as7004t

# Settings are read line by line, never sourced: the custom LCD text is free text.
as7_load_cfg() {
  local f line
  for f in $AS7_PLG/default.cfg $AS7_CFG; do
    [[ -f $f ]] || continue
    while IFS= read -r line || [[ -n $line ]]; do
      line=${line%$'\r'}
      [[ $line =~ ^([A-Z][A-Z0-9_]*)=\"(.*)\"$ ]] || continue
      printf -v "${BASH_REMATCH[1]}" '%s' "${BASH_REMATCH[2]}"
    done < "$f"
  done
}
as7_num() { [[ $1 =~ ^[0-9]+$ ]] && echo "$1" || echo "$2"; }

# as7_notify severity(normal|warning|alert) subject description [message]
as7_notify() {
  local args=(-e "AS7004T Front Panel Tools" -i "$1" -s "$2" -d "$3" -l "/Settings/AS7004TTools")
  [[ -n $4 ]] && args+=(-m "$4")
  /usr/local/emhttp/webGui/scripts/notify "${args[@]}" >/dev/null 2>&1
}

# The alert log (as7004t-alert.sh): raise, event, resolve, clear. While any alert is not cleared the
# LCD shows only the alerts. `as7_alert raise` succeeds only when it opened a new entry. The plugin's own
# callers sound their own alarm patterns, so their alerts don't beep again; other new alerts (the LCD
# daemon's disk problems) beep in as7004t-alert.sh.
as7_alert() { AS7_ALERT_QUIET=1 $AS7_PLG/scripts/as7004t-alert.sh "$@"; }

as7_hwmon() {  # directory of the hwmon device with this name
  local d
  for d in /sys/class/hwmon/hwmon*; do
    [[ "$(cat "$d/name" 2>/dev/null)" == "$1" ]] && { echo "$d"; return 0; }
  done
  return 1
}
as7_cpu_temp() {
  local d; d=$(as7_hwmon coretemp) || { echo 0; return; }
  echo $(( $(cat "$d/temp1_input" 2>/dev/null || echo 0) / 1000 ))
}

# Front-panel buzzer (the board's PC speaker): fail, hot, reset, error or once. Runs in the background.
as7_beep() {
  [[ ${BEEP_ENABLE:-yes} == yes ]] || return 0
  # 7-9>&-: the background beep must not hold a caller's lock (the fan curve's instance lock)
  setsid $AS7_PLG/bin/openlcmd -beep "$1" >/dev/null 2>&1 </dev/null 7>&- 8>&- 9>&- &
}
# A repeating alarm stays quiet after a front-button press made since it started (arg: start time).
as7_beep_muted() { (( $(stat -c %Y $AS7_TMP/beep_mute 2>/dev/null || echo 0) >= $1 )); }