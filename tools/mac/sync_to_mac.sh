#!/bin/bash
# Copies the repo (no build outputs) from this computer to a Mac (~/Github/GMNFC):  MAC_HOST=<ssh name> bash tools/mac/sync_to_mac.sh
set -e
cd "$(dirname "$0")/../../.."
tar cf - --exclude=out --exclude='_work*' --exclude=.git GMNFC \
  | ssh -o BatchMode=yes "${MAC_HOST:?ssh name of the Mac}" 'mkdir -p ~/Github && cd ~/Github && rm -rf GMNFC && tar xmf -'
