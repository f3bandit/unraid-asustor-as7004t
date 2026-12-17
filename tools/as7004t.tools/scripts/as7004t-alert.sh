#!/bin/bash
# AS7004T Front panel tools: the alert log. Every error, failure and reset the plugin sees is logged
# here with when it was raised, when the problem ended (resolved) and when it was cleared on the
# settings page. While any alert is not cleared the LCD shows only the alerts. Cleared alerts stay
# in the log, marked with the time they were cleared.
#
#   raise KEY SEVERITY LCD1 LCD2 MESSAGE [FILE]   a problem that lasts (fan failed, overheating, disk):
#                                                 callers raise it at every check while it lasts; a new
#                                                 entry is made only when none is open (exit 0), so a
#                                                 problem that is still going comes back if cleared
#   event KEY SEVERITY LCD1 LCD2 MESSAGE [FILE]   a one-off (an unexpected reset): always a new entry
#   resolve KEY                                   the problem has ended (it stays on the LCD until cleared)
#   clear ID|all                                  mark cleared (the settings page)
#   active                                        open entries (not cleared)
#   ongoing KEY                                   exit 0 if KEY has an entry not cleared and not resolved
#
# Log: /boot/config/plugins/as7004t.tools/alerts.log, one entry per line:
#   id|key|severity|raised|resolved|cleared|lcd line 1|lcd line 2|file|message
# Copyright (C) 2026 f3bandit. MIT License.
. /usr/local/emhttp/plugins/as7004t.tools/scripts/as7004t-lib.sh
LOGF=$AS7_FLASH/alerts.log
KEEP=500
mkdir -p $AS7_TMP $AS7_FLASH
touch $LOGF
exec 7>$AS7_TMP/alerts.lock
flock -w 10 7 || { echo "alert log busy" >&2; exit 2; }

clean() { printf '%s' "$1" | tr -d '|\r' | tr '\n' ' '; }
now=$(date '+%F %T')

# A new alert beeps on the front-panel buzzer (five beeps for an alert, one for a warning), unless the
# caller sounds its own alarm (AS7_ALERT_QUIET set: the fan curve and the reset check, through as7_alert).
alert_beep() {
  [[ -n $AS7_ALERT_QUIET ]] && return 0
  as7_load_cfg
  case "$1" in alert) as7_beep error ;; warning) as7_beep once ;; esac
}

add() {  # key severity lcd1 lcd2 message file resolved
  local id
  id=$(( $(awk -F'|' 'BEGIN{m=0} $1+0>m{m=$1+0} END{print m}' $LOGF) + 1 ))
  printf '%s|%s|%s|%s|%s||%s|%s|%s|%s\n' "$id" "$(clean "$1")" "$(clean "$2")" "$now" "$7" \
    "$(clean "${3:0:16}")" "$(clean "${4:0:16}")" "$(clean "$6")" "$(clean "$5")" >> $LOGF
  # keep the log to KEEP entries: drop the oldest cleared ones first
  if (( $(wc -l < $LOGF) > KEEP )); then
    awk -F'|' -v keep=$KEEP 'NR==FNR { n++; if ($6 != "") c++; next }
      { if ($6 != "" && n - drop > keep && drop < c) { drop++; next } print }' $LOGF $LOGF > $LOGF.tmp &&
      cat $LOGF.tmp > $LOGF; rm -f $LOGF.tmp
  fi
  sync
}

edit() {  # awk program that rewrites the log in place
  awk -F'|' -v OFS='|' -v now="$now" "$@" $LOGF > $LOGF.tmp && cat $LOGF.tmp > $LOGF
  rm -f $LOGF.tmp; sync
}

case "$1" in
  raise)
    [[ -n $2 ]] || exit 2
    # open and still ongoing: nothing new
    awk -F'|' -v k="$(clean "$2")" '$2==k && $5=="" && $6=="" {f=1} END{exit !f}' $LOGF && exit 1
    add "$2" "$3" "$4" "$5" "$6" "$7" ""
    alert_beep "$3"
    ;;
  event)
    [[ -n $2 ]] || exit 2
    add "$2" "$3" "$4" "$5" "$6" "$7" "$now"
    alert_beep "$3"
    ;;
  resolve)
    edit -v k="$(clean "$2")" '$2==k && $5=="" { $5=now } { print }'
    ;;
  clear)
    if [[ $2 == all ]]; then edit '$6=="" { $6=now } { print }'
    elif [[ $2 =~ ^[0-9]+$ ]]; then edit -v id="$2" '$1==id && $6=="" { $6=now } { print }'
    else exit 2; fi
    ;;
  active)
    awk -F'|' '$6==""' $LOGF
    ;;
  ongoing)
    awk -F'|' -v k="$(clean "$2")" '$2==k && $5=="" && $6=="" {f=1} END{exit !f}' $LOGF
    exit $?
    ;;
  *) echo "usage: $0 raise|event KEY SEVERITY LCD1 LCD2 MESSAGE [FILE] | resolve KEY | clear ID|all | active | ongoing KEY"; exit 2 ;;
esac
exit 0
