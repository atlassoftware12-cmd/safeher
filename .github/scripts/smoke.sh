#!/bin/bash
# Installs the APK on the running emulator, opens it, and reports whether it is still
# running 25 s later. Prints any crash from logcat so it shows in the job log.
set -x
APK=$(ls app/build/app/outputs/flutter-apk/app-x86_64-release.apk)
adb logcat -c
adb install -r "$APK"
adb shell am start -W -n com.safeher.safeher/.MainActivity
sleep 25
adb exec-out screencap -p > smoke-screen.png
adb logcat -d > smoke-logcat.txt
adb logcat -d -b crash > smoke-crash.txt || true
echo "===== CRASH BUFFER ====="; cat smoke-crash.txt
echo "===== FATAL ====="; grep -n -A40 "FATAL EXCEPTION\|AndroidRuntime" smoke-logcat.txt | head -150
echo "===== FLUTTER ====="; grep -n " flutter \|E/flutter" smoke-logcat.txt | head -60
if adb shell pidof com.safeher.safeher; then echo "SMOKE: app still running"; else echo "SMOKE: app is NOT running"; exit 1; fi
