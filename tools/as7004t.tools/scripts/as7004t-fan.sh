#!/bin/bash
# AS7004T Front panel tools: fan curve for the ASUSTOR AS7004T (IT8728F pwm1, asustor_it87 driver).
#
# Follows the hottest hard drive and the CPU, and changes speed gradually: up quickly when
# something warms, down slowly, so the fan never jumps between idle and loud the way an on/off
# threshold does. Below the low temperatures the fan stays at the minimum; drives between low and
# mid ramp to the mid speed, mid to high ramp to full; the CPU ramps from its low to its high
# temperature. SSDs are ignored (they idle warm) and sleeping drives are not woken.
#
# Fan guard: if the fan reads 0 rpm while it is being driven (a fan that stalls at low speed,
# e.g. a Noctua below its rated minimum, or a dead fan), the speed is raised until it spins and
# a notification is sent. Overheat failsafe: past the CPU or drive limit the fan goes to full
# speed whatever the curve says, with a notification, until the temperatures drop again.
# Both also beep on the front-panel buzzer (repeated every BEEP_REPEAT minutes; a button press silences).
# Settings: the plugin's settings page (/boot/config/plugins/as7004t.tools/as7004t.tools.cfg).
# Copyright (C) 2026 f3bandit. MIT License.

. /usr/local/emhttp/plugins/as7004t.tools/scripts/as7004t-lib.sh
as7_load_cfg
PWM_MIN=$(as7_num "$FAN_PWM_MIN" 30); PWM_MAX=255
HDD_LOW=$(as7_num "$FAN_HDD_LOW" 40); HDD_MID=$(as7_num "$FAN_HDD_MID" 46); PWM_MID=$(as7_num "$FAN_PWM_MID" 90); HDD_HIGH=$(as7_num "$FAN_HDD_HIGH" 50)
CPU_LOW=$(as7_num "$FAN_CPU_LOW" 65); CPU_HIGH=$(as7_num "$FAN_CPU_HIGH" 80)
INTERVAL=$(as7_num "$FAN_INTERVAL" 20)
FS_CPU=$(as7_num "$FAILSAFE_CPU" 90); FS_HDD=$(as7_num "$FAILSAFE_HDD" 55)
REPEAT=$(( $(as7_num "$BEEP_REPEAT" 1) * 60 ))   # seconds between alarm beeps, 0 = once
(( PWM_MIN < 30 )) && PWM_MIN=30   # this fan spins up at PWM 0: never go below 30
(( PWM_MID < PWM_MIN )) && PWM_MID=$PWM_MIN
(( HDD_MID <= HDD_LOW )) && HDD_MID=$(( HDD_LOW + 1 ))
(( HDD_HIGH <= HDD_MID )) && HDD_HIGH=$(( HDD_MID + 1 ))
(( CPU_HIGH <= CPU_LOW )) && CPU_HIGH=$(( CPU_LOW + 1 ))
(( INTERVAL < 5 )) && INTERVAL=5
STEP_UP=25; STEP_DOWN=5; HDD_EVERY=3

log() { logger -t as7004t-fan "$*"; }

hw=$(as7_hwmon it8728) || { log "it8728 not found (is asustor_it87 loaded?)"; exit 1; }
PWM=$hw/pwm1; FAN=$hw/fan1_input

mkdir -p $AS7_TMP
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

log "started on $PWM (min $PWM_MIN, drives $HDD_LOW/$HDD_MID/$HDD_HIGH C, CPU $CPU_LOW/$CPU_HIGH C, every $INTERVAL s, guard $FAN_GUARD, failsafe $FAILSAFE_ENABLE at CPU $FS_CPU C / drives $FS_HDD C)"
n=0; hdd=0; last=""
floor=$PWM_MIN      # raised by the fan guard when the fan stalls at the configured minimum
stall=0; dead=0     # consecutive 0 rpm readings while driven
stalled=0           # the guard raised the minimum and the fan has not spun since
hot=0               # overheat failsafe active
hot_t=0; dead_t=0; hot_beep=0; dead_beep=0   # alarm start and last beep times

# beep again for a running alarm every REPEAT seconds, unless a front button was pressed since it started
alarm_repeat() {  # pattern start_var last_var
  local now=$(date +%s)
  (( REPEAT > 0 )) || return 0
  as7_beep_muted ${!2} && return 0
  (( now - ${!3} >= REPEAT )) || return 0
  printf -v $3 '%s' $now
  as7_beep $1
}

# Alerts left open by an earlier run (e.g. before Apply on the settings page): the raised minimum
# starts over, so fan_stall is resolved now; fan_fail and overheat only once their problem is seen
# gone (so a restart during a failure makes no duplicate entry).
# Resolved alerts stay on the LCD until cleared on the settings page.
as7_alert resolve fan_stall
# a fan that had failed (0 rpm at full speed) is checked at full speed again first, not from the minimum
carry=0
as7_alert ongoing fan_fail && { floor=$PWM_MAX; carry=1; }
while :; do
  (( n % HDD_EVERY == 0 )) && hdd=$(hdd_max)
  cpu=$(as7_cpu_temp)
  if (( hdd <= HDD_MID )); then
    t_hdd=$(lerp $hdd $HDD_LOW $HDD_MID $floor $PWM_MID)
  else
    t_hdd=$(lerp $hdd $HDD_MID $HDD_HIGH $PWM_MID $PWM_MAX)
  fi
  (( t_hdd < floor )) && t_hdd=$floor
  t_cpu=$(lerp $cpu $CPU_LOW $CPU_HIGH $floor $PWM_MAX)
  target=$(( t_hdd > t_cpu ? t_hdd : t_cpu ))

  # Overheat failsafe: full speed past the limits, until 10 C (CPU) / 3 C (drives) below them.
  if [[ $FAILSAFE_ENABLE == yes ]]; then
    if (( !hot )) && { (( cpu >= FS_CPU )) || (( hdd >= FS_HDD )); }; then
      hot=1
      log "OVERHEAT: CPU ${cpu}C, hottest drive ${hdd}C: fan to full speed"
    elif (( hot )) && (( cpu < FS_CPU - 10 )) && (( hdd < FS_HDD - 3 )); then
      hot=0
      log "temperatures back to normal: CPU ${cpu}C, hottest drive ${hdd}C"
      as7_alert resolve overheat
      as7_notify normal "AS7004T temperatures normal" "CPU ${cpu} C, hottest drive ${hdd} C: back to the fan curve"
    fi
  fi
  if (( hot )); then
    target=$PWM_MAX
    # raised at every check while it lasts: a new entry (and its notification and beeps) only when none
    # is open, e.g. the first time, or after it was cleared on the settings page while still too hot
    if as7_alert raise overheat alert "OVERHEAT FAN MAX" "CPU ${cpu}C HDD ${hdd}C" \
         "Overheating: CPU ${cpu} C, hottest drive ${hdd} C (limits $FS_CPU C / $FS_HDD C); fan set to full speed"; then
      hot_t=$(date +%s); hot_beep=$hot_t; as7_beep hot
      as7_notify alert "AS7004T overheating" "CPU ${cpu} C, hottest drive ${hdd} C: fan set to full speed" \
        "Limits: CPU $FS_CPU C, drives $FS_HDD C. Check that the fan spins and the vents are clear."
    else
      alarm_repeat hot hot_t hot_beep
    fi
  fi

  # Full speed asked for from the LCD menu (System > Fan full 5 min).
  if [[ -f $AS7_TMP/fan_override ]]; then
    # as7_num: only a plain number may reach the arithmetic, which would evaluate anything else
    if (( $(as7_num "$(cat $AS7_TMP/fan_override 2>/dev/null)" 0) > $(date +%s) )); then target=$PWM_MAX
    else rm -f $AS7_TMP/fan_override; fi
  fi

  if (( n == 0 )) || (( hot )); then
    cur=$target   # first pass: straight to the curve (a stop leaves the fan at 150); failsafe: at once
  elif (( target > cur )); then
    cur=$(( target - cur > STEP_UP ? cur + STEP_UP : target ))
  elif (( target < cur )); then
    cur=$(( cur - target > STEP_DOWN ? cur - STEP_DOWN : target ))
  fi
  echo $cur > $PWM
  if [[ "$target" != "$last" ]]; then log "hdd ${hdd}C cpu ${cpu}C pwm $cur (target $target, $(cat $FAN) rpm)"; last=$target; fi

  # Fan guard: two readings of 0 rpm in a row while driven.
  if [[ $FAN_GUARD == yes ]] && (( n > 0 )); then
    rpm=$(cat $FAN 2>/dev/null || echo 0)
    if (( rpm == 0 )); then
      stall=$(( stall + 1 ))
      if (( stall >= 2 )); then
        if (( cur < PWM_MAX )); then
          old=$cur
          floor=$(( cur + 30 > PWM_MAX ? PWM_MAX : cur + 30 )); cur=$floor; echo $cur > $PWM
          log "fan guard: 0 rpm at PWM $old, raised the minimum to $floor"
          stalled=1
          if as7_alert raise fan_stall warning "FAN STALLED" "min PWM now $floor" \
               "Fan stalled at PWM $old; the fan guard raised its minimum (until the fan curve restarts). Run Measure my fan and use its suggested minimum."; then
            as7_beep once
            as7_notify warning "AS7004T fan stalled" "The fan stopped at PWM $old; its minimum is raised until it spins (until the fan curve restarts)" \
              "Run Measure my fan on the settings page and use its suggested minimum."
          fi
          stall=0
        else
          dead=$(( dead + 1 ))
          if (( dead == 2 )); then log "fan guard: 0 rpm at full speed: fan failed or unplugged"; fi
          if (( dead >= 2 )); then
            if as7_alert raise fan_fail alert "FAN FAILED!" "0 rpm at full" \
                 "The fan reads 0 rpm at full speed: it has failed or is unplugged. The NAS has one fan."; then
              dead_t=$(date +%s); dead_beep=$dead_t; as7_beep fail
              as7_notify alert "AS7004T fan not spinning" "The fan reads 0 rpm at full speed: it has failed or is unplugged" \
                "The NAS has one fan. Shut it down and replace or reconnect the fan."
            else
              alarm_repeat fail dead_t dead_beep
            fi
          fi
        fi
      fi
    else
      if (( dead >= 2 )); then
        # it was dead at full speed and now spins (e.g. plugged back in): back to the set minimum,
        # the guard raises it again if this fan stalls there
        log "fan guard: fan spinning again ($rpm rpm), minimum back to $PWM_MIN"
        floor=$PWM_MIN
        as7_alert resolve fan_fail
        as7_notify normal "AS7004T fan spinning again" "$rpm rpm"
      fi
      if (( stalled )); then as7_alert resolve fan_stall; stalled=0; fi
      if (( carry )); then   # the fan that had failed spins again: resolve it, back to the set minimum
        floor=$PWM_MIN; carry=0
        as7_alert resolve fan_fail
      fi
      stall=0; dead=0
    fi
  fi

  # an overheat alert left open by an earlier run is resolved once this run sees normal temperatures
  (( n == 0 && !hot )) && as7_alert resolve overheat

  n=$((n + 1))
  sleep $INTERVAL 9>&- &   # 9>&-: the sleep must not hold the instance lock after a stop
  wait $!
done