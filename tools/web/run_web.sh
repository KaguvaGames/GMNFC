#!/bin/bash
# Exports the demo for HTML5 on this Windows machine and runs the self-test in a headless Edge, twice at the same time: as
# it is, and with tests/web/fake_ndefreader.js in the page, which plays a phone's Web NFC with one tag.
#     bash tools/web/run_web.sh <new work folder>
cd "$(dirname "$0")/../.." || exit 1
W="$(realpath -m "${1:?new work folder}")"; mkdir -p "$W"
powershell -NoProfile -ExecutionPolicy Bypass -File tools/web/build_html5.ps1 -Out "$(cygpath -w "$W")" || exit 1
PORT=$((20000 + RANDOM % 10000))
powershell -NoProfile -ExecutionPolicy Bypass -File tools/windows/nfc_serve.ps1 -Root "$(cygpath -w "$W/site")" -Port $PORT > "$W/serve.log" 2>&1 &
for _ in $(seq 60); do grep -q serving "$W/serve.log" 2>/dev/null && break; sleep 0.5; done
node tools/web/nfc_cdp.mjs "http://localhost:$PORT/index.html?autotest=1" "$W/plain" tools/web/plan_autotest.json & A=$!
INJECT=tests/web/fake_ndefreader.js node tools/web/nfc_cdp.mjs "http://localhost:$PORT/index.html?autotest=card" "$W/fake" tools/web/plan_autotest.json & B=$!
wait $A $B
node -e "fetch('http://localhost:$PORT/__stop').catch(()=>{})"
for D in plain fake; do echo "== $D"; grep -E "\] (FAIL|INFO|start|done|checks|PASS \[card)|\[exception\]|\[timeout\]|Unhandled|\[cdp-error\]" "$W/$D/console.txt" | cut -c1-300; done
