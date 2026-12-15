#!/bin/bash
# AS7004T Front panel tools: measure the installed fan's low end. Steps the PWM from 100 down to 30
# and records the speed at each step, finds where the fan stalls (if it does) and the PWM it needs
# to start again, and suggests a minimum for the fan curve. The IT8728F changes the fan speed
# gradually (about 37 rpm a second with the stock fan), so each step waits until the reading stops
# changing, up to 3 minutes. The fan curve is paused meanwhile and restarted after. Aborts to full
# speed if the CPU passes 80 C.
# Progress: /tmp/as7004t/fanmeasure.json (read by the settings page).
# Copyright (C) 2026 f3bandit. MIT License.
. /usr/local/emhttp/plugins/as7004t.tools/scripts/as7004t-lib.sh
OUT=$AS7_TMP/fanmeasure.json
SAVE=$AS7_FLASH/fanmeasure.json
mkdir -p $AS7_TMP
exec 8>$AS7_TMP/fanmeasure.lock
flock -n 8 || { echo "already measuring"; exit 1; }

hw=$(as7_hwmon it8728) || { echo '{"state":"error","msg":"fan driver not loaded"}' > $OUT; exit 1; }
PWM=$hw/pwm1; FAN=$hw/fan1_input
steps=(); state=measuring; msg=""; cur_pwm=""; cur_rpm=""
write() {
  local s=""; local IFS=,; s="${steps[*]}"
  printf '{"state":"%s","msg":"%s","now":[%s],"steps":[%s]%s}\n' "$state" "$msg" "${cur_pwm:+$cur_pwm,$cur_rpm}" "$s" "${1:+,$1}" > $OUT.tmp && mv $OUT.tmp $OUT
}
restore() {
  as7_load_cfg
  if [[ $FAN_ENABLE == yes ]]; then setsid $AS7_PLG/scripts/as7004t-fan.sh >/dev/null 2>&1 </dev/null 8>&- &
  else echo 150 > $PWM; fi
}
hot() { (( $(as7_cpu_temp) >= 80 )); }
read_at() {  # set PWM, wait until the reading settles (3 readings within 2%, or 180 s), print rpm
  local p=$1 r prev=-1 same=0 t=0
  echo $p > $PWM
  while (( t < 180 )); do
    sleep 3; t=$(( t + 3 ))
    r=$(cat $FAN 2>/dev/null || echo 0)
    cur_pwm=$p; cur_rpm=$r; write
    if (( prev >= 0 )) && (( (r > prev ? r - prev : prev - r) <= (prev / 50 > 10 ? prev / 50 : 10) )); then
      same=$(( same + 1 )); (( same >= 2 )) && break
    else same=0; fi
    prev=$r
  done
  echo $r
}

logger -t as7004t-fan "measuring the fan (curve paused)"
write
pkill -f as7004t-fan.sh 2>/dev/null
for _ in $(seq 60); do pgrep -f as7004t-fan.sh >/dev/null || break; sleep 0.5; done
echo 1 > $hw/pwm1_enable

low=100; low_rpm=0; stall=0
for p in 100 80 60 50 40 30; do
  if hot; then echo 255 > $PWM; state=error; msg="CPU passed 80 C: stopped, fan at full speed"; write; restore; exit 1; fi
  r=$(read_at $p); steps+=("[$p,$r]"); write
  if (( r == 0 )); then stall=$p; break; fi
  low=$p; low_rpm=$r
done
start=0
if (( stall )); then
  # from standstill, find the PWM it needs to start again
  for (( p = stall + 5; p <= low + 20 && p <= 255; p += 5 )); do
    r=$(read_at $p); steps+=("[$p,$r]"); write
    if (( r > 0 )); then start=$p; break; fi
  done
  (( start )) || start=$low
  suggest=$(( start + 10 ))   # a margin above where it starts again
else
  suggest=$low                  # never stalled: the lowest step is fine
fi
(( suggest < 30 )) && suggest=30
(( suggest > 255 )) && suggest=255
state="done"
msg=""
if (( stall )); then msg+="Stalls at PWM $stall (spins at $low: $low_rpm rpm); starts again at PWM $start."
else msg+="Still spinning at PWM $low ($low_rpm rpm)."; fi
msg+=" Suggested minimum: PWM $suggest."
write "\"stall_pwm\":$stall,\"start_pwm\":$start,\"suggest\":$suggest,\"when\":\"$(date '+%F %R')\""
cp $OUT $SAVE 2>/dev/null
logger -t as7004t-fan "fan measured: $msg"
restore
