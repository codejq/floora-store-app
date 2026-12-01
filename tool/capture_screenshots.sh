#!/usr/bin/env bash
# Called by .github/workflows/screenshots.yml inside a running emulator.
set -x
OUT=screenshots
mkdir -p "$OUT"
PKG=com.floorastore.app

adb shell settings put system screen_off_timeout 600000
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1

shot() { sleep "${2:-8}"; adb exec-out screencap -p > "$OUT/$1.png"; }

# Screen size -> bottom-nav coordinates (6 tabs, RTL: home is right-most).
read -r W H < <(adb shell wm size | sed -E 's/.* ([0-9]+)x([0-9]+).*/\1 \2/')
D=$(adb shell wm density | sed -E 's/.* ([0-9]+).*/\1/' | tail -1)
NAV_Y=$(( H - (48 + 32) * D / 160 ))   # system gesture bar + half of the 64dp tab bar
tab() { adb shell input tap $(( W * (11 - 2 * $1) / 12 )) "$NAV_Y"; }   # $1 = 0..5

shot 01_home 45
adb shell input swipe $((W/2)) $((H*7/10)) $((W/2)) $((H*3/10)) 400
shot 02_home_scrolled 6
tab 1; shot 03_categories 6          # store menu drawer
adb shell input keyevent KEYCODE_BACK; sleep 3
tab 0; sleep 12
adb shell input tap $((W*3/4)) $((H*45/100)); shot 04_product 15   # open a product
tab 3; shot 05_cart 12
tab 5; shot 06_more_menu 4
adb shell input keyevent KEYCODE_BACK
tab 0; sleep 40   # let background pre-caching finish

# Offline mode demo.
adb shell svc wifi disable
adb shell svc data disable
sleep 5
adb shell input swipe $((W/2)) $((H*7/10)) $((W/2)) $((H*4/10)) 400
shot 07_offline_saved_copy 6
tab 3; shot 08_offline_screen 8
adb shell svc wifi enable
adb shell svc data enable

ls -la "$OUT"
