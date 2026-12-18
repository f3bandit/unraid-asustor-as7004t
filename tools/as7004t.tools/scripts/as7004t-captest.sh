#!/bin/bash
# AS7004T Front panel tools: CPU cap test. Finds the highest CPU clock this board holds under full
# all-core AVX2 load with the installed CPU, the way the 2.6 GHz default was found on an i5-4570.
#
# The load is numpy matrix multiplication on all threads (OpenBLAS, AVX2/FMA): the same load that
# reset the NAS at 3.0 GHz and held at 2.6 GHz for 10 minutes on the i5-4570. numpy is installed
# with pip into RAM (a root-only folder in /tmp) for the test and is gone after a reboot. Needs Python 3 with pip, which
# stock Unraid does not include (the Python Toolkit plugin by Kurotaku provides it).
#
# Steps up from the start clock; each step runs the load for the set time. The first step that
# resets the NAS ends the test: at the next boot the plugin records it and recommends one step
# below the highest clock that passed. A 10-minute run at the recommended clock confirms it; if
# that resets, the recommendation drops one more step. Turbo is off during the test. The test
# stops at 95 C (a cooling limit, not a power one) and can be cancelled from the settings page.
#
# Usage: as7004t-captest.sh start <start MHz> <step MHz> <seconds per step> | cancel | boot-check
# State (kept on the flash drive so it survives the reset): captest/state, captest/log
# Copyright (C) 2026 f3bandit. MIT License.
. /usr/local/emhttp/plugins/as7004t.tools/scripts/as7004t-lib.sh
ST=$AS7_FLASH/captest
RUN=/tmp/as7004t-captest   # what root runs: only root may write here
NP=$RUN/np
CONFIRM_SECS=600
CPU=/sys/devices/system/cpu
mkdir -p $ST $AS7_TMP

st_get() { sed -n "s/^$1=//p" $ST/state 2>/dev/null; }
st_set() {  # st_set key value ... (written and synced at once: the next step may reset the NAS)
  local k v
  touch $ST/state
  while (( $# >= 2 )); do
    k=$1; v=$2; shift 2
    if grep -q "^$k=" $ST/state; then sed -i "s|^$k=.*|$k=$v|" $ST/state; else echo "$k=$v" >> $ST/state; fi
  done
  sync
}
log() { echo "$(date '+%F %T') $*" >> $ST/log; sync; logger -t as7004t-captest "$*"; }

set_clock() {  # MHz, turbo off
  local c
  [[ -w $CPU/intel_pstate/no_turbo ]] && echo 1 > $CPU/intel_pstate/no_turbo
  for c in $CPU/cpu[0-9]*/cpufreq/scaling_max_freq; do echo $(( $1 * 1000 )) > $c; done
}
restore_clock() { $AS7_PLG/scripts/rc.as7004t cpu >/dev/null 2>&1; }

pkg_watts() {  # average package power over 2 s
  local e=/sys/class/powercap/intel-rapl:0/energy_uj a b
  [[ -r $e ]] || { echo "-"; return; }
  a=$(cat $e); sleep 2; b=$(cat $e)
  (( b >= a )) && echo $(( (b - a) / 2000000 )) || echo "-"
}

# run_load MHz seconds: 0 passed, 1 cancelled, 2 too hot, 3 load failed
run_load() {
  local mhz=$1 secs=$2 pid end t w maxw=0 maxt=0
  set_clock $mhz
  OPENBLAS_NUM_THREADS=$(nproc) PYTHONPATH=$NP setsid python3 $RUN/load.py $secs >$RUN/load.out 2>&1 </dev/null 8>&- &
  pid=$!
  end=$(( $(date +%s) + secs + 30 ))
  while kill -0 $pid 2>/dev/null; do
    [[ -f $AS7_TMP/captest.cancel ]] && { kill $pid; wait $pid 2>/dev/null; return 1; }
    w=$(pkg_watts); t=$(as7_cpu_temp)
    [[ $w =~ ^[0-9]+$ ]] && (( w > maxw )) && maxw=$w
    (( t > maxt )) && maxt=$t
    st_set watts "$w" temp "$t"
    if (( t >= 95 )); then kill $pid; wait $pid 2>/dev/null; log "$mhz MHz: stopped at $t C (cooling limit)"; return 2; fi
    (( $(date +%s) > end )) && { kill $pid; break; }
  done
  wait $pid 2>/dev/null
  grep -q '^done' $RUN/load.out || { log "$mhz MHz: the load did not run: $(tail -n 2 $RUN/load.out | tr '\n' ' ')"; return 3; }
  log "$mhz MHz: passed $secs s (max ${maxw} W, ${maxt} C)"
  return 0
}

finish() {  # status recommended message
  st_set status "$1" recommended "$2" phase "" current ""
  log "$3"
  rm -f $AS7_TMP/captest.cancel
  restore_clock
  case $1 in
    done) as7_notify normal "AS7004T CPU cap test finished" "$3" "Apply the recommended clock on the settings page (CPU clock cap)." ;;
    *)    as7_notify warning "AS7004T CPU cap test stopped" "$3" ;;
  esac
}

case "$1" in
start)
  exec 8>$AS7_TMP/captest.lock
  flock -n 8 || { echo "a test is already running"; exit 1; }
  start=$(as7_num "$2" 2600); step=$(as7_num "$3" 200); secs=$(as7_num "$4" 120)
  (( step < 100 )) && step=100; (( secs < 60 )) && secs=60
  rm -f $AS7_TMP/captest.cancel
  : > $ST/log; rm -f $ST/state
  st_set status preparing start $start step $step secs $secs passed "" current "" recommended "" phase ""
  log "CPU cap test: $(sed -n 's/^model name\s*:\s*//p' /proc/cpuinfo | head -n1), start $start MHz, step $step MHz, $secs s per step"
  # A folder that is already there is used only when it is root's own and closed to everyone else.
  if ! mkdir -m 700 $RUN 2>/dev/null && [[ -L $RUN || ! -d $RUN || $(stat -c '%u %a' $RUN) != "0 700" ]]; then
    finish error "" "$RUN exists and is not a root-only folder: test not run"; exit 1
  fi
  if ! command -v python3 >/dev/null || ! python3 -m pip --version >/dev/null 2>&1; then
    finish error "" "Python 3 with pip is not installed (install the Python Toolkit plugin from Apps): test not run"; exit 1
  fi
  if ! PYTHONPATH=$NP python3 -c "import numpy" 2>/dev/null; then
    log "installing numpy with pip into $NP (RAM) for the test load"
    if ! python3 -m pip install -q --disable-pip-version-check --root-user-action=ignore --target $NP numpy >>$ST/log 2>&1; then
      finish error "" "could not install numpy (no internet, or pip failed): test not run"; exit 1
    fi
  fi
  cat > $RUN/load.py <<'EOF'
import sys, time
import numpy as np
dur = float(sys.argv[1])
a = np.random.rand(2048, 2048).astype(np.float32)
b = np.random.rand(2048, 2048).astype(np.float32)
t0 = time.time(); n = 0
while time.time() - t0 < dur:
    c = a @ b; n += 1
print("done", n, "matmuls in", round(time.time() - t0, 1), "s")
EOF
  [[ -w $CPU/intel_pstate/no_turbo ]] && echo 1 > $CPU/intel_pstate/no_turbo
  base=$(( $(cat $CPU/cpu0/cpufreq/cpuinfo_max_freq) / 1000 ))   # highest clock without turbo
  (( start > base )) && start=$base
  passed=""
  st_set status running phase search
  for (( mhz = start; mhz <= base; mhz += step )); do
    st_set current $mhz
    log "testing $mhz MHz for $secs s"
    run_load $mhz $secs; r=$?
    case $r in
      0) passed=$mhz; st_set passed $mhz ;;
      1) finish cancelled "" "cancelled at $mhz MHz"; exit 0 ;;
      2) break ;;
      3) finish error "" "test load failed at $mhz MHz"; exit 1 ;;
    esac
  done
  [[ -n $passed ]] || { finish error "" "the first step ($start MHz) got too hot: improve cooling and try again"; exit 1; }
  # No reset up to here: the highest clock that passed is the recommendation (a reset would have
  # stopped the test and left a one-step margin; reaching the base clock or 95 C leaves none needed).
  rec=$passed
  st_set phase confirm current $rec
  log "confirming $rec MHz for $CONFIRM_SECS s"
  run_load $rec $CONFIRM_SECS; r=$?
  case $r in
    0) finish "done" $rec "Recommended: $rec MHz (highest clock that passed; held $CONFIRM_SECS s at $rec MHz). No reset during the test." ;;
    1) finish cancelled "" "cancelled while confirming $rec MHz" ;;
    2) finish "done" $(( rec - step )) "Recommended: $(( rec - step )) MHz ($rec MHz reached 95 C during the confirm run)" ;;
    *) finish error "" "test load failed while confirming" ;;
  esac
  ;;
cancel)
  touch $AS7_TMP/captest.cancel
  ;;
boot-check)
  # At boot: a test that was running when the NAS reset ended at the clock it was on.
  s=$(st_get status)
  [[ $s == running ]] || exit 0
  # a clean reboot during the test is not a reset: Unraid logs an unclean shutdown only after a reset
  if ! grep -q 'emhttpd: unclean shutdown detected' /var/log/syslog; then
    st_set status cancelled phase "" current ""
    log "the NAS was restarted cleanly during the test: cancelled (no result)"
    exit 0
  fi
  cur=$(st_get current); passed=$(st_get passed); step=$(as7_num "$(st_get step)" 200); phase=$(st_get phase)
  if [[ $phase == confirm ]]; then rec=$(( cur - step )); why="the NAS reset during the 10-minute confirm run at $cur MHz"
  elif [[ -n $passed ]]; then rec=$(( passed - step )); why="the NAS reset at $cur MHz; $passed MHz passed"
  else rec=$(( cur - 2 * step )); why="the NAS reset at the first step, $cur MHz: run the test again starting lower"; fi
  st_set status "done" recommended $rec phase "" current "" failed $cur
  log "Recommended: $rec MHz ($why)"
  as7_notify warning "AS7004T CPU cap test: reset at $cur MHz" "Recommended clock: $rec MHz ($why)" \
    "This reset was caused by the test. Apply the recommended clock on the settings page (CPU clock cap)."
  echo "$cur"
  ;;
*) echo "usage: $0 start <start MHz> <step MHz> <seconds> | cancel | boot-check"; exit 1 ;;
esac
