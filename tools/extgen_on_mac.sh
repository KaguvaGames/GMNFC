#!/bin/bash
# Runs extgen on a Mac (~/tools/extgen) and copies the generated files back:  MAC_HOST=<ssh name> bash tools/extgen_on_mac.sh
# Then: perl tools/patch_extcore_web.pl (extgen's ExtensionCore on the web) and python tools/make_ext_yy.py (files, options).
set -e
cd "$(dirname "$0")/.."
E=source/GMNFC_gml/extensions/GMNFC; W='~/gmx/gmnfc_gen'
S="ssh -o BatchMode=yes ${MAC_HOST:?ssh name of the Mac}"
tar cf - --exclude=out source/GMNFC_gml docs 2>/dev/null | $S "rm -rf $W && mkdir -p $W && cd $W && tar xf - 2>/dev/null; cd $W/$E/source && ~/tools/extgen/extgen --config config.json 2>&1 | tail -8"
$S "cd $W && tar cf - $E/source $E/GMNFC.yy $E/injections $E/AndroidSource source/GMNFC_gml/scripts/GMNFC_API source/GMNFC_gml/scripts/ExtensionCore_api docs/extgen_docs.js 2>/dev/null; rm -rf $W" | tar xmf -
perl tools/patch_extcore_web.pl source/GMNFC_gml/scripts/ExtensionCore_api/ExtensionCore_api.gml
python tools/make_ext_yy.py
