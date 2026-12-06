#!/usr/bin/env bash
# Emulator check: account -> login opens the Salla login window; WhatsApp button leaves the app.
set -x
OUT=screenshots; mkdir -p "$OUT"
PKG=com.floorastore.app
adb shell settings put system screen_off_timeout 600000
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1
shot() { sleep "${2:-6}"; adb exec-out screencap -p > "$OUT/$1.png"; }
read -r W H < <(adb shell wm size | sed -E 's/.* ([0-9]+)x([0-9]+).*/\1 \2/')
D=$(adb shell wm density | sed -E 's/.* ([0-9]+).*/\1/' | tail -1)
NAV_Y=$(( H - (48 + 32) * D / 160 ))
tab() { adb shell input tap $(( W * (11 - 2 * $1) / 12 )) "$NAV_Y"; }
# tap the centre of the first UI node whose text/content-desc contains $1
tapnode() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null; adb exec-out cat /sdcard/ui.xml > "$OUT/ui_$2.xml"
  python3 - "$1" "$OUT/ui_$2.xml" <<'PY'
import re,sys,subprocess
want,f=sys.argv[1],sys.argv[2]; x=open(f,encoding='utf-8').read()
for n in re.finditer(r'<node [^>]*>',x):
    s=n.group(0)
    t=(re.search(r'text="([^"]*)"',s).group(1)+' '+re.search(r'content-desc="([^"]*)"',s).group(1))
    if want in t:
        a,b,c,d=map(int,re.search(r'bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"',s).groups())
        subprocess.run(['adb','shell','input','tap',str((a+c)//2),str((b+d)//2)]); print('tapped',t,(a+c)//2,(b+d)//2); break
else: print('NOT FOUND',want)
PY
}
top() { adb shell dumpsys activity activities | grep -m1 -E "topResumedActivity|mResumedActivity" | tee -a "$OUT/top.txt"; }
shot 01_home 45
tab 4; shot 02_account 15
adb shell input tap $((W/2)) $((H*215/1000)); shot 03_login_window 15
top; shot 04_login_window_later 10
adb shell input keyevent KEYCODE_BACK; shot 05_after_close 6
tab 0; sleep 25
for i in 1 2 3; do tapnode "WhatsApp" wa | grep -q tapped && break; sleep 10; done; shot 06_whatsapp 8; top
ls -la "$OUT"
