#!/bin/bash
# The self-test with a virtual NTAG213 behind this machine's real PC/SC service. On Ubuntu, with sudo:
#     bash tools/linux/virtual_tag.sh <command that runs the demo with GMNFC_AUTOTEST=card>      (/tmp/gmnfc_watch 3: only look)
# It installs pcscd and vsmartcard-vpcd when they are missing and removes what it installed.
cd "$(dirname "$0")/../.." || exit 1
N=source/GMNFC_gml/extensions/GMNFC/source/src/native
g++ -std=c++17 -I $N tests/native/watch.cpp $N/nfc_reader.cpp $N/nfc_pcsc.cpp -o /tmp/gmnfc_watch -pthread -ldl || exit 1
have() { dpkg-query -W -f '${Status} ${Package}\n' | grep '^install ok' | cut -d' ' -f4 | sort; }
have > /tmp/gmnfc_before.txt
sudo apt-get install -y -q pcscd vsmartcard-vpcd > /tmp/gmnfc_apt.log 2>&1 || { tail -5 /tmp/gmnfc_apt.log; exit 1; }
NEW=$(have | comm -13 /tmp/gmnfc_before.txt -); echo "installed for this test:" $NEW
sudo systemctl stop pcscd.socket pcscd.service 2>/dev/null
sudo pcscd --foreground --disable-polkit > /tmp/gmnfc_pcscd.log 2>&1 &
sleep 2
python3 tests/native/virtual_ntag.py 100 > /tmp/gmnfc_card.log 2>&1 & CARD=$!
sleep 1
"$@"
sleep 1; kill -0 $CARD 2>/dev/null && kill $CARD; wait $CARD 2>/dev/null; cat /tmp/gmnfc_card.log
echo "== a passport"
python3 tests/native/virtual_ntag.py 6 passport > /tmp/gmnfc_card2.log 2>&1 & CARD=$!
/tmp/gmnfc_watch 3
wait $CARD; cat /tmp/gmnfc_card2.log
sudo pkill -x pcscd
[ -z "$NEW" ] || sudo apt-get purge -y -q $NEW > /tmp/gmnfc_apt2.log 2>&1
have | comm -13 /tmp/gmnfc_before.txt - | sed 's/^/still there: /'
