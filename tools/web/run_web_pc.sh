#!/bin/bash
# Like run_web.sh, but another Windows PC exports the demo and runs the two browsers; this machine needs only ssh and node.
#     PC=<ssh name> PC_DIR='C:\new\work\folder' bash tools/web/run_web_pc.sh <output folder>
cd "$(dirname "$0")/../.." || exit 1
: "${PC:?ssh name of the PC}"; OUT="${1:?output folder}"; W="${PC_DIR:?new work folder on the PC}"; mkdir -p "$OUT"
PS="powershell -NoProfile -ExecutionPolicy Bypass -File $W\\repo\\tools"
ssh "$PC" "mkdir $W\\repo" 2>/dev/null || { echo "$W is there already: give a new folder"; exit 1; }
tar cf - --exclude=out --exclude=third_party tools source | ssh "$PC" "cd /d $W\\repo && tar xmf -" 2>/dev/null
ssh "$PC" "$PS\\web\\build_html5.ps1 -Out $W\\web" 2>/dev/null | tail -30 | tee "$OUT/build.txt"
grep -q "site ok" "$OUT/build.txt" || exit 1
PORT=$((20000 + RANDOM % 9000))
ssh "$PC" "$PS\\windows\\nfc_serve.ps1 -Root $W\\web\\site -Port $PORT" > "$OUT/serve.log" 2>/dev/null </dev/null & S=$!
for _ in $(seq 60); do grep -q serving "$OUT/serve.log" && break; kill -0 $S 2>/dev/null || { echo "no server"; exit 1; }; sleep 0.5; done
one() { # <name> <word> <port> [script for the page]
    ssh -L $3:127.0.0.1:$3 "$PC" "$PS\\windows\\edge_task.ps1 -Port $3 -ProfileDir $W\\edge_$1" > "$OUT/edge_$1.log" 2>/dev/null </dev/null &
    EDGE_PORT=$3 INJECT="$4" node tools/web/nfc_cdp.mjs "http://localhost:$PORT/index.html?autotest=$2" "$OUT/$1" tools/web/plan_autotest.json
}
one plain 1 $((PORT + 10000)) "" & A=$!; one fake card $((PORT + 10001)) tests/web/fake_ndefreader.js & B=$!
wait $A $B
ssh "$PC" "powershell -NoProfile -Command \"try { Invoke-WebRequest -UseBasicParsing http://localhost:$PORT/__stop | Out-Null } catch { }\"" 2>/dev/null
for D in plain fake; do echo "== $D"; grep -E "\] (FAIL|INFO|start|done|checks|PASS \[card)|\[exception\]|\[timeout\]|Unhandled|\[cdp-error\]" "$OUT/$D/console.txt" | cut -c1-300; done
