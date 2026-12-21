# More steps for run_emulator.sh, with an APK whose option "Start the game from tags" is on for kaguva.com:creature:
#     WAIT=12 AFTER=tools/android/start_from_tag.sh DEX=<send_tag.dex> bash tools/android/run_emulator.sh <output folder> <apk>
# send_tag.dex: tests/android/SendTag.java through javac and d8. It sends the same intent as Android's NFC service.
$A push "$DEX" /data/local/tmp/send_tag.dex >/dev/null
tag() { $A shell "CLASSPATH=/data/local/tmp/send_tag.dex app_process / SendTag $1 '{\"nick\":\"$2\",\"level\":3,\"hue\":40}'" 2>&1 | tail -3; sleep "${3:-3}"; }
seen() { $A logcat -d -s yoyo:V | grep -o "started by a tag.*" | tail -1; }
$A shell am force-stop $P; sleep 1; $A logcat -c
echo "-- another game's tag"; tag other.com:thing Nobody 2; $A shell pidof $P >/dev/null && echo "FAIL: it started" || echo "PASS: the game stays closed"
echo "-- the game is closed"; tag kaguva.com:creature Coldstart 10; seen | grep Coldstart && echo PASS || echo FAIL
$A exec-out screencap -p > "$O/${N}_tag_closed.png"
echo "-- the game is open"; tag kaguva.com:creature Warmstart 3; seen | grep Warmstart && echo PASS || echo FAIL
$A exec-out screencap -p > "$O/${N}_tag_open.png"
$A shell rm /data/local/tmp/send_tag.dex
$A logcat -d | grep -E "FATAL|AndroidRuntime: " | head
