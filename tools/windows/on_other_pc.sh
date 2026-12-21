#!/bin/bash
# Compiles the project with Igor on another Windows PC and runs the self-test in its desktop session.
#     PC=<ssh name> PC_DIR='C:\new\work\folder' bash tools/windows/on_other_pc.sh <folder for the log and pictures>
cd "$(dirname "$0")/../.." || exit 1
OUT="$(realpath -m "${1:?folder for the log and pictures}")"; mkdir -p "$OUT"
W="${PC_DIR:?new work folder on the PC}"; WF="${W//\\//}"; : "${PC:?ssh name of the PC}"
ssh "$PC" "mkdir $W\\GMNFC" 2>/dev/null || { echo "$W\\GMNFC is there already: give a new folder"; exit 1; }
tar cf - --exclude=out --exclude=third_party --exclude="*.zip" --transform "s,^GMNFC_gml,source/GMNFC_gml," tools/windows -C source GMNFC_gml | ssh "$PC" "cd /d $W\\GMNFC && tar xmf -"
ssh "$PC" "powershell -NoProfile -ExecutionPolicy Bypass -File $W\\GMNFC\\tools\\windows\\nfc_task.ps1 -Root $W\\GMNFC -Work $W\\work" | tee "$OUT/windows.txt" | grep -vE "^PASS" | head -60
scp -q "$PC:$WF/work/out/gmnfc_autotest_*" "$OUT/" 2>/dev/null
ls "$OUT"
