#!/bin/bash
set -x
A=$(which adb); adb() { timeout -k 5 90 $A "$@"; }
P=com.jvisawesome.retropocket
mkdir -p out
adb root; sleep 5; adb wait-for-device
adb shell wm size 540x1200; adb shell wm density 210
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb logcat -c
adb shell settings put global hide_error_dialogs 1
adb shell am force-stop com.google.android.apps.nexuslauncher
adb shell settings put global window_animation_scale 0
sleep 20
adb shell settings put secure immersive_mode_confirmations confirmed
adb shell am start -W -n $P/.MainActivity; sleep 12
adb exec-out screencap -p > out/1-library.png
adb push test3d.gba /data/local/tmp/test3d.gba
adb shell "chmod 644 /data/local/tmp/test3d.gba; run-as $P sh -c 'mkdir -p files/roms; cat /data/local/tmp/test3d.gba > files/roms/test3d.gba; ls -la files/roms'"
adb shell am force-stop $P
adb shell am start -W -n $P/.MainActivity; sleep 4
adb shell am start -n $P/.EmulatorActivity --es rom_path /data/user/0/$P/files/roms/test3d.gba; sleep 10
adb exec-out screencap -p > out/2-game-2d.png
adb shell input keyevent 4; sleep 4
adb exec-out screencap -p > out/3-menu.png
tap() { adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null; adb shell uiautomator dump /sdcard/u.xml >/dev/null; adb pull /sdcard/u.xml out/u.xml >/dev/null; python3 - "$1" <<'PY'
import re,sys,subprocess
s=open('out/u.xml').read()
m=re.search(r'text="[^"]*'+re.escape(sys.argv[1])+r'[^"]*"[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',s)
print('found',bool(m),re.findall(r'text="([^"]+)"',s))
if m:
    a=list(map(int,m.groups())); subprocess.run(['timeout','60','adb','shell','input','tap',str((a[0]+a[2])//2),str((a[1]+a[3])//2)])
PY
}
tap "Get the 3D world"; sleep 15; tap "Get the 3D world"
adb exec-out screencap -p > out/4-downloading.png
set +x
for i in $(seq 1 60); do
  [ $i = 6 ] && ! adb shell "run-as $P ls no_backup/emerald3d" && break
  adb shell run-as $P ls no_backup/emerald3d/pack/installed.json 2>/dev/null | grep -q installed && break
  adb shell "run-as $P sh -c 'du -sm no_backup/emerald3d'"; sleep 10
done
set -x; sleep 5; adb exec-out screencap -p > out/5-installed.png; adb logcat -d | grep -E 'RetroPocket|AndroidRuntime|libc  ' > out/log5.txt; date
tap "Resume"; sleep 60; adb shell "debuggerd -b \$(pidof $P)" > out/stacksA.txt
adb exec-out screencap -p > out/6-3d.png; date; adb shell top -b -n 1 -m 8 > out/top6.txt; adb logcat -d | grep -E 'RetroPocket|AndroidRuntime|libc  |ANR' > out/log6.txt; true
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 1; sleep 40
adb exec-out screencap -p > out/7-3d-landscape.png
adb shell input keyevent 4; sleep 8; tap "3D world ON"; sleep 15
adb exec-out screencap -p > out/8-off.png
adb shell input keyevent 4; sleep 6; tap "3D world OFF"; sleep 40
adb exec-out screencap -p > out/9-on-again.png
adb shell input keyevent 4; sleep 6; tap "Library"; sleep 10
adb exec-out screencap -p > out/10-library.png
adb shell dumpsys meminfo $P | head -40 > out/mem.txt
adb logcat -d | grep -E 'RetroPocket|AndroidRuntime|DEBUG  |libc  |GraphicsPack' > out/log.txt
adb shell pidof $P > out/pid.txt
adb shell 'cat /data/anr/anr_* 2>/dev/null' > out/anr.txt; adb logcat -d | grep -A12 'ANR in' > out/anrlog.txt
true
