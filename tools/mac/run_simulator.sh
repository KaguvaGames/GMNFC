#!/bin/bash
# Runs the app of ios_build.sh sim in an iOS simulator of its own and waits for the self-test. The
# simulator has no NFC: this tests the native layer's "not there" answers, the GML and the pretend reader.
#     bash tools/mac/run_simulator.sh [app] [output folder] [seconds]
set -u
APP="${1:-/tmp/gmnfc_ios_sim/GMNFC.app}"; OUT="${2:-/tmp/gmnfc_ios_sim/out}"; MAX="${3:-240}"
SIM_NAME=gmnfc_autotest_sim; B=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$APP/Info.plist")
case "$B" in com.kaguva.*) ;; *) echo "refusing bundle id $B"; exit 1;; esac
rm -rf "$OUT"; mkdir -p "$OUT"
UDID=$(xcrun simctl list devices | grep " $SIM_NAME (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
if [ -z "$UDID" ]; then
    # the newest general iOS (not one made for a single model), and the newest iPhone it accepts
    RUNTIME=$(xcrun simctl list runtimes | grep -E "^iOS " | grep -v unavailable | grep -vE "SimRuntime\.iOS-[0-9-]+-iPhone" | tail -1 | sed -E 's/.* - (com\.apple\.[^ ]+).*/\1/')
    for TYPE in $(xcrun simctl list devicetypes | grep -E "^iPhone [0-9]+ \(" | sed -E 's/.*\((com\.apple\.[^)]+)\).*/\1/' | sort -t- -k2 -n -r); do
        UDID=$(xcrun simctl create "$SIM_NAME" "$TYPE" "$RUNTIME" 2>/dev/null) && break
    done
fi
trap 'xcrun simctl shutdown "$UDID" 2>/dev/null; [ -n "${KEEP:-}" ] || xcrun simctl delete "$UDID" 2>/dev/null' EXIT
xcrun simctl boot "$UDID" 2>/dev/null; xcrun simctl bootstatus "$UDID" -b > /dev/null 2>&1
xcrun simctl uninstall "$UDID" "$B" 2>/dev/null
xcrun simctl install "$UDID" "$APP" || { echo "INSTALL FAILED"; exit 1; }
xcrun simctl launch --console-pty "$UDID" "$B" > "$OUT/console.log" 2>&1 & LPID=$!
DATA=""; S=0; LOG=""
while [ $S -lt $MAX ]; do
    sleep 2; S=$((S + 2))
    [ -z "$DATA" ] && DATA=$(xcrun simctl get_app_container "$UDID" "$B" data 2>/dev/null)
    LOG=$(find "$DATA" -name gmnfc_autotest_log.txt 2>/dev/null | head -1)
    [ -n "$LOG" ] && grep -q "RESULT=" "$LOG" && break
    kill -0 $LPID 2>/dev/null || { echo "app ended"; break; }
done
sleep 2; xcrun simctl io "$UDID" screenshot "$OUT/end.png" >/dev/null 2>&1
xcrun simctl terminate "$UDID" "$B" 2>/dev/null; kill $LPID 2>/dev/null
if [ -n "$LOG" ]; then cp "$LOG" "$OUT/"; cat "$LOG" | cut -c1-400; else echo "NO LOG after ${S}s"; tail -30 "$OUT/console.log"; fi
