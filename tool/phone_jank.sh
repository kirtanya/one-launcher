#!/bin/bash
# Measures how smooth the phone home feels on a real phone: goes Home, runs a fixed gesture route
# (tool/perf_bench.sh's swipes plus the folder list and pull-to-search) and prints frame stats from
# SurfaceFlinger timestats (Flutter draws into a SurfaceView, `dumpsys gfxinfo` sees nothing), the
# PERF lines of a `--dart-define=PERF_LOG=true` build (UI vs raster thread), then 10 s idle.
# Usage: PHONE=<serial> tool/phone_jank.sh [label]
set -e
ADB=~/Library/Android/sdk/platform-tools/adb
S=${PHONE:?set PHONE=serial}
P=${PKG:-com.kirtanya.one_launcher}
L=${1:-run}
ph(){ "$ADB" -s "$S" "$@"; }
stats(){ ph shell dumpsys SurfaceFlinger --timestats -dump | awk -v l="$1" -v p="$P" '
  /^layerName = / && index($0, "SurfaceView[" p "/") {on=1; next}
  /^layerName = / {on=0}
  on && /^totalFrames/ {tf+=$3}
  on && /present2present histogram/ {getline; n=split($0,a," "); for(i=1;i<=n;i++){split(a[i],kv,"="); ms=kv[1]+0; c=kv[2]+0; if(c>0){H[ms]+=c; t+=c; if(ms>20) slow+=c}}; on=0}
  END { if(!t){print l": no frames"; exit}
    s=0; for(ms=0;ms<=1000;ms++) if(ms in H){s+=H[ms]; if(!p50 && s>=t*.5)p50=ms; if(!p90 && s>=t*.9)p90=ms; if(!p99 && s>=t*.99)p99=ms}
    printf "%s: frames=%d p50=%sms p90=%sms p99=%sms over20ms=%.1f%%\n", l, tf, p50, p90, p99, 100*slow/t }'; }
read W H < <(ph shell wm size | awk -F'[ x]' '/Physical/{print $3, $4}')
x(){ echo $(( $1 * W / 1080 )); }; y(){ echo $(( $1 * H / 2400 )); }
sw(){ ph shell input swipe "$(x $1)" "$(y $2)" "$(x $3)" "$(y $4)" "$5"; sleep "${6:-0.6}"; }
ph shell input keyevent HOME; sleep 1; ph shell input keyevent HOME; sleep 2
ph logcat -c
ph shell dumpsys SurfaceFlinger --timestats -enable -clear >/dev/null
for i in 1 2 3; do sw 900 450 150 450 180; done      # top carousel left ×3
for i in 1 2 3; do sw 150 450 900 450 180; done      # carousel right ×3
sw 540 330 540 1500 220 1.2                          # pull down → search
ph shell input keyevent BACK; sleep 1
sw 540 950 540 150 160                               # sheet up (fling)
for i in 1 2 3; do sw 1050 1900 1050 700 140; done   # list fling up ×3
for i in 1 2 3; do sw 1050 800 1050 2000 140; done   # list fling down ×3
sw 540 330 540 1900 160                              # sheet down
for i in 1 2 3; do sw 1050 2000 1050 1100 300; done  # slow drags
sleep 2.5
stats "$L route"
ph logcat -d | grep -o "PERF.*" | sed "s/^/$L /" || true
ph shell dumpsys SurfaceFlinger --timestats -clear >/dev/null; sleep 10
stats "$L idle 10s"
ph shell dumpsys SurfaceFlinger --timestats -disable >/dev/null
