"""Writes extensions/GMNFC/GMNFC.yy: the files per platform, the options and what they put into the Android manifest and
the iOS property list. The function list of the native library is extgen's: it is kept as it is.
Run after every extgen run (tools/extgen_on_mac.sh does) and when the options change:  python tools/make_ext_yy.py"""
import json, os, re, sys, uuid
sys.dont_write_bytecode = True

N = "GMNFC"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
YY = os.path.join(ROOT, "source", N + "_gml", "extensions", N, N + ".yy")
MAC, IOS, ANDROID, HTML5, WINDOWS, LINUX = 2, 4, 8, 32, 64, 128
NATIVE = MAC | IOS | ANDROID | WINDOWS | LINUX

old = {}
if os.path.exists(YY):
    old = json.loads(re.sub(r",(\s*[}\]])", r"\1", open(YY, encoding="utf-8").read()))
funcs = next((f["functions"] for f in old.get("files", []) if f["filename"] == N + ".ext"), [])

BOOL, STRING, LABEL = 0, 2, 5


def opt(name, kind, default, display, desc=""):
    return {"$GMExtensionOption": "", "%Name": name, "defaultValue": default, "description": desc, "displayName": display,
            "exportToINI": False, "extensionId": None, "guid": str(uuid.uuid5(uuid.NAMESPACE_URL, "gmnfc-option-" + name)),
            "hidden": False, "listItems": [], "name": name, "optType": kind, "resourceType": "GMExtensionOption",
            "resourceVersion": "2.0"}


options = [
    opt("__label_android", LABEL, "", "ANDROID"),
    opt("AndroidStartFromTag", BOOL, "False", "Start the game from tags",
        "A tag with a record of the type below starts the game, also when it is closed. nfc_launch_listen() tells which tag it was."),
    opt("AndroidStartDomain", STRING, "example.com", "Start: your domain",
        "The part before the colon of the name you give nfc_record_data(), in small letters. For \"example.com:creature\": example.com"),
    opt("AndroidStartType", STRING, "creature", "Start: your type",
        "The part after the colon, in small letters. For \"example.com:creature\": creature"),
    opt("AndroidShare", BOOL, "False", "Share a message with other phones",
        "nfc_share_start() shows the game's own message to another phone, which reads it like a tag. Adds a service for the "
        "NDEF application only (host card emulation); it never copies a tag or an id."),
    opt("AndroidNeedsNFC", BOOL, "False", "Only for phones with NFC",
        "Google Play then hides the game from phones without NFC. Off: everybody can install it."),
    opt("__label_ios", LABEL, "", "IOS"),
    opt("IOSUse", BOOL, "False", "Use NFC on iPhone",
        "Writes the entitlement for tag reading. Needs the capability \"NFC Tag Reading\" on your App ID (developer.apple.com) and a "
        "provisioning profile made after you turned it on; without them Xcode can't sign the game."),
    opt("IOSUsage", STRING, "Reads and writes the tags of your figures and cards.", "Why the game uses NFC",
        "iOS wants this text (NFCReaderUsageDescription) in every game that uses NFC."),
]
O = "${YYEXTOPT_" + N + "_"


def when(option, text):
    return f"<toExpand condition='{O}{option}}}'>\n{text}\n</toExpand>\n"


android = f"""
<YYAndroidManifestManifestInject>
<uses-feature android:name="android.hardware.nfc" android:required="{O}AndroidNeedsNFC}}" />
{when("AndroidShare", '<uses-feature android:name="android.hardware.nfc.hce" android:required="false" />')}</YYAndroidManifestManifestInject>

<YYAndroidManifestApplicationInject>
{when("AndroidShare", '''<service android:name=".GMNFCShare" android:exported="true" android:permission="android.permission.BIND_NFC_SERVICE">
<intent-filter>
<action android:name="android.nfc.cardemulation.action.HOST_APDU_SERVICE" />
</intent-filter>
<meta-data android:name="android.nfc.cardemulation.host_apdu_service" android:resource="@xml/gmnfc_share" />
</service>''')}</YYAndroidManifestApplicationInject>

<YYAndroidManifestActivityInject>
{when("AndroidStartFromTag", f'''<intent-filter>
<action android:name="android.nfc.action.NDEF_DISCOVERED" />
<category android:name="android.intent.category.DEFAULT" />
<data android:scheme="vnd.android.nfc" android:host="ext" android:pathPrefix="/{O}AndroidStartDomain}}:{O}AndroidStartType}}" />
</intent-filter>''')}</YYAndroidManifestActivityInject>
"""
ios = f"""
<YYIosPlist>
{when("IOSUse", f"<key>NFCReaderUsageDescription</key>{chr(10)}<string>{O}IOSUsage}}</string>{chr(10)}"
     "<key>com.apple.developer.nfc.readersession.iso7816.select-identifiers</key>" + chr(10) + "<array><string>D2760000850101</string></array>")}</YYIosPlist>

<YYIosEntitlements>
{when("IOSUse", f"<key>com.apple.developer.nfc.readersession.formats</key>{chr(10)}<array><string>TAG</string></array>")}</YYIosEntitlements>
"""


def fw(name, weak=False):
    return {"$GMExtensionFrameworkEntry": "", "%Name": name, "embed": 0, "name": name, "resourceType": "GMExtensionFrameworkEntry",
            "resourceVersion": "2.0", "weakReference": weak}


def proxy(name, mask):
    return {"$GMProxyFile": "", "%Name": name, "name": name, "resourceType": "GMProxyFile", "resourceVersion": "2.0", "TargetMask": mask}


def file(name, kind, targets, functions, proxies=()):
    return {"$GMExtensionFile": "v1", "%Name": "", "constants": [], "copyToTargets": targets, "filename": name, "final": "",
            "functions": functions, "init": "", "kind": kind, "name": "", "origname": "", "ProxyFiles": list(proxies),
            "resourceType": "GMExtensionFile", "resourceVersion": "2.0", "uncompress": False, "usesRunnerInterface": False}


def js(name, args, returns):  # 1 = text, 2 = number
    return {"$GMExtensionFunction": "", "%Name": name, "argCount": len(args), "args": args, "documentation": "", "externalName": name,
            "help": "", "hidden": True, "kind": 5, "name": name, "resourceType": "GMExtensionFunction", "resourceVersion": "2.0", "returnType": returns}


web = [js("__nfc_web_info", [], 1), js("__nfc_web_start", [], 2), js("__nfc_web_stop", [], 2), js("__nfc_web_take", [], 1),
       js("__nfc_web_request", [2, 1, 2, 1], 2)]

d = {
    "$GMExtension": "", "%Name": N, "androidactivityinject": None, "androidclassname": N,
    "androidcodeinjection": android.replace("\n", "\r\n"), "androidinject": None, "androidmanifestinject": None,
    "androidPermissions": ["android.permission.NFC"], "androidProps": True,
    "androidsourcedir": "", "author": "Kaguva Games", "classname": N, "copyToTargets": NATIVE | HTML5,
    "description": "NFC tags: read, write and lock NDEF messages on stickers, cards and figures. Android, iOS, Chrome on Android, USB readers on desktops, and a pretend reader.",
    "exportToGame": True, "extensionVersion": "1.0.0",
    "files": [file(N + ".ext", 4, NATIVE, funcs, [proxy("lib" + N + ".dylib", 1), proxy(N + ".dll", 6), proxy("lib" + N + ".so", 7)]),
              file(N + ".js", 5, HTML5, web)],
    "gradleinject": None, "hasConvertedCodeInjection": True, "helpfile": "", "HTML5CodeInjection": "", "html5Props": True,
    "IncludedResources": [], "installdir": "", "iosCocoaPodDependencies": "", "iosCocoaPods": "",
    "ioscodeinjection": ios.replace("\n", "\r\n"), "iosdelegatename": "", "iosplistinject": "", "iosProps": True,
    "iosSystemFrameworkEntries": [fw("CoreNFC.framework", True)],
    "iosThirdPartyFrameworkEntries": [fw(N + ".xcframework")],
    "license": "", "maccompilerflags": "", "maclinkerflags": "", "macsourcedir": "", "name": N, "options": options,
    "optionsFile": "options.json", "packageId": "", "parent": {"name": N, "path": "folders/" + N + ".yy"}, "productId": "",
    "resourceType": "GMExtension", "resourceVersion": "2.0", "sourcedir": "", "supportedTargets": -1, "tvosclassname": None,
    "tvosCocoaPodDependencies": "", "tvosCocoaPods": "", "tvoscodeinjection": "", "tvosdelegatename": None,
    "tvosmaccompilerflags": "", "tvosmaclinkerflags": "", "tvosplistinject": None, "tvosProps": False,
    "tvosSystemFrameworkEntries": [], "tvosThirdPartyFrameworkEntries": [],
}
with open(YY, "w", encoding="utf-8", newline="\n") as f:
    json.dump(d, f, indent=2)
    f.write("\n")
print("wrote", YY, len(funcs), "functions", len(options), "options")
