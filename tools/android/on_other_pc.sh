#!/bin/bash
# Builds an APK on another Windows PC:
#     PC=<ssh name> PC_DIR='C:\new\work\folder' DROID='C:\android' bash tools/android/on_other_pc.sh <output folder> [configuration] [project folder]
# %DROID% there holds jdk17, sdk, gm_user (see build_android.ps1) and the runtime with its "android" part.
cd "$(dirname "$0")/../.." || exit 1
: "${PC:?ssh name of the PC}" "${DROID:?folder with jdk17, sdk, gm_user, runtime}"
OUT="${1:?output folder}"; C="${2:-Autotest}"; P="${3:-source/GMNFC_gml}"; W="${PC_DIR:?new work folder on the PC}"; WF="${W//\\//}"; mkdir -p "$OUT"
ssh "$PC" "mkdir $W\\p $W\\tools\\android" 2>/dev/null || { echo "$W is there already: give a new folder"; exit 1; }
tar cf - -C "$P" --exclude=out --exclude=third_party . | ssh "$PC" "cd /d $W\\p && tar xmf -" 2>/dev/null
tar cf - tools/android | ssh "$PC" "cd /d $W && tar xmf -" 2>/dev/null
ssh "$PC" "powershell -NoProfile -ExecutionPolicy Bypass -File $W\\tools\\android\\build_android.ps1 -Config $C -Out $W\\out -Project $W\\p -Android $DROID -Runtime $DROID\\runtime-2024.14.4.268" 2>&1 | grep -v '^\*\*' | tail -5
scp -q "$PC:$WF/out/*.apk" "$OUT/gmnfc_$C.apk"; scp -q "$PC:$WF/out/*.log" "$OUT/gmnfc_$C.log"
tr -d '\0' < "$OUT/gmnfc_$C.log" | grep -iE "went wrong|duplicate class|error:|BUILD |Could not" | tail -12
ls -la "$OUT"
