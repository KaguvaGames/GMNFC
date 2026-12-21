#!/bin/bash
# Builds one native library on another machine, runs tests/native there and brings the library back.
#   PC=<ssh name> PC_DIR='C:\new\folder' [PC_TOOLS='C:\tools'] bash tools/build_natives.sh windows
#   LINUX=<ssh name> [RUN=<command prefix>]                   bash tools/build_natives.sh linux
#   MAC_HOST=<ssh name> [MAC_QUEUE=<command prefix>]          bash tools/build_natives.sh mac|ios
set -o pipefail; cd "$(dirname "$0")/.." || exit 1
E=source/GMNFC_gml/extensions/GMNFC; B="ssh -o BatchMode=yes"; T="-std=c++17 -O1 -Wall -Wextra -I $E/source/src/native tests/native/test_reader.cpp $E/source/src/native/nfc_reader.cpp $E/source/src/native/nfc_pcsc.cpp"
pack() { tar cf - --exclude=out --exclude='*.zip' --exclude='*.dll' --exclude='*.so' --exclude='*.dylib' $E tests tools; }
case "$1" in
windows)
    W="${PC_DIR:?}"; WF="${W//\\//}"
    $B "${PC:?}" "mkdir $W" 2>/dev/null || { echo "$W is there already: give a new folder"; exit 1; }
    pack | $B $PC "cd /d $W && tar xmf -" 2>/dev/null
    $B $PC "powershell -NoProfile -ExecutionPolicy Bypass -File $W\\tools\\windows\\build_dll.ps1 ${PC_TOOLS:+-Tools $PC_TOOLS}"
    scp -q "$PC:$WF/$E/GMNFC.dll" $E/ && ls -l $E/GMNFC.dll; grep -aoiE '[a-z]:\\[a-z]+\\[ -~]*' $E/GMNFC.dll | head -3 ;;
linux)
    $B "${LINUX:?}" 'mkdir -p ~/Github/GMNFC' ; pack | $B $LINUX 'cd ~/Github/GMNFC && tar xmf -'
    $B $LINUX "cd ~/Github/GMNFC && RUN='$RUN' bash tools/linux/build.sh; g++ $T -o /tmp/gmnfc_test -pthread -ldl && timeout 60 /tmp/gmnfc_test; g++ -fsanitize=thread $T -o /tmp/gmnfc_tsan -pthread -ldl && timeout 100 setarch -R /tmp/gmnfc_tsan 2>&1 | grep -E 'WARNING|RESULT|FAIL' | sort | uniq -c"
    scp -q "$LINUX:Github/GMNFC/$E/libGMNFC.so" $E/ && ls -l $E/libGMNFC.so ;;
mac|ios)
    $B "${MAC_HOST:?}" 'mkdir -p ~/Github/GMNFC'; pack | $B $MAC_HOST 'cd ~/Github/GMNFC && tar xmf - 2>/dev/null'
    $B $MAC_HOST "cd ~/Github/GMNFC && $MAC_QUEUE bash tools/mac/build_native.sh $1"
    if [ "$1" = mac ]; then
        $B $MAC_HOST "cd ~/Github/GMNFC && clang++ $T -framework PCSC -o /tmp/gmnfc_test && /tmp/gmnfc_test"
        scp -q "$MAC_HOST:Github/GMNFC/$E/libGMNFC.dylib" $E/ && ls -l $E/libGMNFC.dylib
    else mkdir -p $E/iOSSourceFromMac; scp -q "$MAC_HOST:Github/GMNFC/$E/iOSSourceFromMac/GMNFC.zip" $E/iOSSourceFromMac/ && ls -l $E/iOSSourceFromMac; fi ;;
esac
