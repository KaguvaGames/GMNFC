"""Writes the .yy files of the scripts and the demo, and GMNFC.yyp, by hand (never gm-cli resourcetool):
    python tools/gen_demo_yy.py"""
import os, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
G = os.path.join(ROOT, 'source', 'GMNFC_gml')
sys.path.insert(0, os.path.join(ROOT, 'tools'))
from demo_templates import *

EV = {"Create_0": (0, 0), "Step_0": (0, 3), "Draw_64": (64, 8)}
O, R = 'obj_nfc_demo', 'rm_nfc_demo'
d = os.path.join(G, 'objects', O)
write(os.path.join(d, O + '.yy'), object_yy(O, [EV[f[:-4]] for f in sorted(os.listdir(d)) if f.endswith('.gml')], None))
LIB = ["GMNFC_ndef", "GMNFC_type2", "GMNFC_functions", "GMNFC_simulator"]  # "GMNFC" is the name of the extension
DEMO = ["scr_nfc_demo", "scr_nfc_tests"]
for s in ["GMNFC_API"] + LIB:
    write(os.path.join(G, 'scripts', s, s + '.yy'), script_yy(s).replace('{"name":"Scripts","path":"folders/Demo/Scripts.yy",}', '{"name":"GMNFC","path":"folders/GMNFC.yy",}'))
for s in DEMO:
    write(os.path.join(G, 'scripts', s, s + '.yy'), script_yy(s))
write(os.path.join(G, 'rooms', R, R + '.yy'), room_yy(R, [O]))
res = [("ExtensionCore", "extensions/ExtensionCore/ExtensionCore.yy"), ("GMNFC", "extensions/GMNFC/GMNFC.yy")]
res += [(s, f"scripts/{s}/{s}.yy") for s in ["ExtensionCore_api", "ExtensionCore_exports", "GMNFC_API"] + LIB + DEMO]
res += [(O, f"objects/{O}/{O}.yy"), (R, f"rooms/{R}/{R}.yy")]
write(os.path.join(G, 'GMNFC.yyp'), project_yy('GMNFC', res, [R]))
missing = [p for _, p in res if not os.path.exists(os.path.join(G, p))]
print(len(res), 'resources', 'MISSING: ' + str(missing) if missing else 'all there')
