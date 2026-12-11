#!/bin/bash
# AS7004T Front panel tools: fan curve for the ASUSTOR AS7004T (IT8728F pwm1, asustor_it87 driver).
#
# Follows the hottest hard drive and the CPU, and changes speed gradually: up quickly when
# something warms, down slowly, so the fan never jumps between idle and loud the way an on/off
# threshold does. Below the low temperatures the fan stays at the minimum; drives between low and
# mid ramp to the mid speed, mid to high ramp to full; the CPU ramps from its low to its high
# temperature. SSDs are ignored (they idle warm) and sleeping drives are not woken.
# Settings: the plugin's settings page (/boot/config/plugins/as7004t.tools/as7004t.tools.cfg).
# Copyright (C) 2026 f3bandit. MIT License.

. /usr/local/emhttp/plugins/as7004t.tools/default.cfg
CFG=/boot/config/plugins/as7004t.tools/as7004t.tools.cfg
[[ -f $CFG ]] && . "$CFG"
num() { [[ $1 =~ ^[0-9]+$ ]] && echo "$1" || echo "$2"; }
PWM_MIN=$(num "$FAN_PWM_MIN" 30); PWM_MAX=255
HDD_LOW=$(num "$FAN_HDD_LOW" 40); HDD_MID=$(num "$FAN_HDD_MID" 46); PWM_MID=$(num "$FAN_PWM_MID" 90); HDD_HIGH=$(num "$FAN_HDD_HIGH" 50)
CPU_LOW=$(num "$FAN_CPU_LOW" 65); CPU_HIGH=$(num "$FAN_CPU_HIGH" 80)
INTERVAL=$(num "$FAN_INTERVAL" 20)
(( PWM_MIN < 30 )) && PWM_MIN=30   # this fan spins up at PWM 0: never go below 30
(( PWM_MID < PWM_MIN )) && PWM_MID=$PWM_MIN
(( HDD_MID <= HDD_LOW )) && HDD_MID=$(( HDD_LOW + 1 ))
(( HDD_HIGH <= HDD_MID )) && HDD_HIGH=$(( HDD_MID + 1 ))
(( CPU_HIGH <= CPU_LOW )) && CPU_HIGH=$(( CPU_LOW + 1 ))
(( INTERVAL < 5 )) && INTERVAL=5
STEP_UP=25; STEP_DOWN=5; HDD_EVERY=3

log() { logger -t as7004t-fan "$*"; }

hw=""
for d in /sys/class/hwmon/hwmon*; do
  [[ "$(cat "$d/name" 2>/dev/null)" == it8728 ]] && hw=$d
done
[[ -n $hw ]] || { log "it8728 not found (is asustor_it87 loaded?)"; exit 1; }
PWM=$hw/pwm1; FAN=$hw/fan1_input

exec 9>/var/run/as7004t-fan.lock
flock -n 9 || { log "already running"; exit 0; }

# On exit, leave the fan in a safe state.
trap 'kill $! 2>/dev/null; echo 150 > $PWM; log "stopped, fan set to 150"; exit 0' TERM INT

echo 1 > "$hw/pwm1_enable"
cur=$(cat $PWM); (( cur < PWM_MIN )) && cur=$PWM_MIN

lerp() {  # lerp t t0 t1 p0 p1
  local t=$1 t0=$2 t1=$3 p0=$4 p1=$5
  (( t <= t0 )) && { echo $p0; return; }
  (( t >= t1 )) && { echo $p1; return; }
  echo $(( p0 + (t - t0) * (p1 - p0) / (t1 - t0) ))
}

hdd_max() {
  local max=0 dev t
  for dev in $(lsblk -dno NAME,ROTA,TYPE | awk '$1 ~ /^sd/ && $2==1 && $3=="disk" {print $1}'); do
    t=$(smartctl -n standby -A /dev/$dev 2>/dev/null | awk '$1==194 || $1==190 {print $10; exit}')
    [[ $t =~ ^[0-9]+$ ]] && (( t > max )) && max=$t
  done
  echo $max
}

cpu_temp() {
  local f
  for f in /sys/class/hwmon/hwmon*/name; do
    if [[ "$(cat "$f")" == coretemp ]]; then
      echo $(( $(cat "${f%name}temp1_input") / 1000 )); return
    fi
  done
  echo 0
}

log "started on $PWM (min $PWM_MIN, drives $HDD_LOW/$HDD_MID/$HDD_HIGH C, CPU $CPU_LOW/$CPU_HIGH C, every $INTERVAL s)"
n=0; hdd=0; last=""
while :; do
  (( n % HDD_EVERY == 0 )) && hdd=$(hdd_max)
  cpu=$(cpu_temp)
  if (( hdd <= HDD_MID )); then
    t_hdd=$(lerp $hdd $HDD_LOW $HDD_MID $PWM_MIN $PWM_MID)
  else
    t_hdd=$(lerp $hdd $HDD_MID $HDD_HIGH $PWM_MID $PWM_MAX)
  fi
  t_cpu=$(lerp $cpu $CPU_LOW $CPU_HIGH $PWM_MIN $PWM_MAX)
  target=$(( t_hdd > t_cpu ? t_hdd : t_cpu ))
  if (( n == 0 )); then
    cur=$target   # first pass: go straight to the curve (a stop leaves the fan at 150)
  elif (( target > cur )); then
    cur=$(( target - cur > STEP_UP ? cur + STEP_UP : target ))
  elif (( target < cur )); then
    cur=$(( cur - target > STEP_DOWN ? cur - STEP_DOWN : target ))
  fi
  echo $cur > $PWM
  if [[ "$target" != "$last" ]]; then log "hdd ${hdd}C cpu ${cpu}C pwm $cur (target $target, $(cat $FAN) rpm)"; last=$target; fi
  n=$((n + 1))
  sleep $INTERVAL 9>&- &   # 9>&-: the sleep must not hold the instance lock after a stop
  wait $!
done
