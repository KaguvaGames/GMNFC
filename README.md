# GMNFC

NFC tags in GameMaker games: figures, cards and posters that a player holds to the phone. Read and write them on Android, iPhone, in
Chrome on Android, and on Windows, macOS and Linux with a USB reader.

- **Scan:** tag found, tag lost, its id and kind, and its message.
- **Messages (NDEF):** texts, web links, posters with a title, data of your own game (also structs), several records in one message.
- **Write** with a size check first and a read-back after it. **Erase. Make read-only**, only after a clear warning.
- **Pages** of NTAG21x and MIFARE Ultralight tags.
- **Start the game from a tag** on Android.
- **A pretend reader** on every platform: blank, full, read-only, damaged and password tags, and tags that are pulled away half-way. You
  can build your game without a phone or a tag.

```gml
nfc_scan_start(function(_event)
{
    if (_event.type != NFCEvent.TagFound) return;
    var _data = nfc_records_find(_event.tag.records, "data", "example.com:creature");
    if (!is_undefined(_data)) show_debug_message(_data.text);

    nfc_ndef_write(_event.tag, [ nfc_record_data("example.com:creature", { nick: "Momo", level: 5 }) ], function(_r)
    {
        show_debug_message(_r.success ? "saved on the figure" : _r.message);
    });
});
```

**[Guide](docs/GUIDE.md)**: set-up, every function, what a real iPhone build needs, problems.

![The demo with the pretend reader](docs/pictures/demo.png)

## What it does not do, on purpose

Payment cards, identity documents, access and transport cards are **refused** before anything is read, and the game does not hear their id.
There is no copying of tags, no playing the part of a tag, and nothing that guesses or breaks keys or passwords.

**A tag's id proves nothing:** chips with any id can be bought. See [What to trust](docs/GUIDE.md#what-to-trust).

## Platforms

| Platform | Needs | Uses |
|---|---|---|
| Android 6 or later, 64-bit | a phone with NFC | reader mode of `NfcAdapter` |
| iPhone 7 or later, iOS 15 or later | the "NFC Tag Reading" capability on your App ID; off by default | Core NFC tag sessions |
| HTML5 | Chrome on Android, https, not inside a frame | Web NFC |
| Windows, macOS, Linux | a USB reader for contactless cards | PC/SC; on Linux `pcscd` and `libpcsclite1` |
| Everything else | | answers `NFCError.Unsupported`; the pretend reader works |

## Test results

On 2026-12-20 to 23, GameMaker runtime 2024.14.4.268. **One real phone (Pixel 9) saw one real card, a contactless bank card,
which it refused as it should. No real tag was read or written, and no USB reader or iPhone with NFC was used: see
[Never tried](#never-tried).**

| Where | Checks | What ran |
|---|---|---|
| Windows 10 | 533 passed, 0 failed | the self-test: NDEF, 1200 damaged messages, three pretend readers, tags pulled away after every page |
| macOS 27 (Apple silicon) | 527 passed, 0 failed | the same |
| Ubuntu 24.04 | 527 passed, 0 failed | the same |
| **Ubuntu 24.04, a virtual NTAG213 behind the system's real PC/SC service** | **543 passed, 0 failed** | also found, read, written, read back, pages, filled up, locked for ever, refused after that. A pretend passport was refused without one command being sent to it |
| HTML5 (Edge) | 527 passed, 0 failed | the same as on Windows |
| HTML5 (Edge) with a pretend Web NFC in the page | 533 passed, 0 failed | also found, written, locked. `node tests/web/test_js.mjs`: 49 passed |
| Android 15 emulator (it has no NFC) | 532 passed, 0 failed | the same; one check is not for Android |
| Android 15 emulator, start from a tag | 3 passed, 0 failed | the same intent that Android sends for a tag: it starts the closed game, reaches the open one, and a tag of another game starts nothing |
| iOS 27 simulator (it has no NFC) | 533 passed, 0 failed | the native part answers "not supported"; the rest is the same |
| **Pixel 9 (Android), a real contactless bank card** | **537 passed, 0 failed** | the self-test, then the card held to the phone: refused at once, and only `IsoDep,NfcA` (the names of its chip's kinds) reached the game. No id, nothing read from it, nothing written |
| iPhone build, unsigned, "Use NFC on iPhone" on | builds | the entitlement and the text are in the project, Core NFC is linked |
| The USB readers' worker (`tests/native`) | 51 passed, 0 failed | on Windows, macOS and Linux, with a pretend reader, and one question to the machine's real PC/SC |

Windows, the Android emulator and the iOS simulator ran again on 2026-12-23, after six checks were added: a refused card now
tells the names of its chip's kinds. The other rows ran on 2026-12-20 and 21, before them.

The checksum over everything written to the pretend tags is the same on every platform.

### Never tried

- **Any real tag.** Tags ran only as pretend and virtual ones. The one real card was a bank card, which is refused.
- **Reading and writing on a real phone:** Android's reading, writing and locking of a tag (the Pixel 9 only found and refused a bank
  card), and all of Core NFC (the sheet, its texts, the 60 seconds, Cancel). This code is compiled and read, not run with a tag. [HANDOFF.md](HANDOFF.md) has the list for the first try.
- Chrome on Android with its real Web NFC.
- Any real USB reader, on any system. PC/SC on Windows and macOS was only asked whether a reader is there.
- An iPhone build that is signed with the NFC capability: it needs the change to your App ID that the guide describes.
- FeliCa and ISO 15693 tags with NDEF (they go through the phone's own functions).

## The demo

`source/GMNFC_gml`: a creature that lives on a tag. Scan, feed it and write it back, put it on a new tag, write texts and links, lock a tag
after the warning. Without a reader, press "Start the pretend reader" and hold pretend tags there.

## What was there before (looked up on 2026-12-20)

- **YoYo Games** publishes no NFC extension: nothing in its public GitHub repositories.
- **Other GameMaker extensions:** none found on GitHub, the marketplace or the forum. NFC plug-ins exist for Unity, Tauri, App Inventor and
  LiveCode; no code of theirs is used here.
- **Names:** "NFC" is the general name of the technology. The **N-Mark** logo is a trademark of the
  [NFC Forum](https://nfc-forum.org/build/branding) and needs its licence, so it is not used here. NTAG, MIFARE and Ultralight are NXP's
  names and Core NFC is Apple's; they appear only to say what works. **GMNFC is not made or endorsed by any of them.**
- **Rules it follows:** [Core NFC](https://developer.apple.com/documentation/corenfc), [Web NFC](https://developer.chrome.com/docs/capabilities/nfc),
  [Android NFC](https://developer.android.com/develop/connectivity/nfc), NXP's data sheet of the
  [NTAG213/215/216](https://www.nxp.com/docs/en/data-sheet/NTAG213_215_216.pdf) (rev 3.2) for the lock bytes.

## Files

| Folder | |
|---|---|
| `source/GMNFC_gml/scripts/GMNFC_*` | the functions you call, NDEF, tag memory, the pretend reader (GML) |
| `source/GMNFC_gml/extensions/GMNFC` | the native part: `source/spec.gmidl` (extgen), C++, Java, Objective-C++, `GMNFC.js` |
| `source/GMNFC_gml/scripts/scr_nfc_tests` | the self-test |
| `tests` | tests of the native part, a virtual tag, a pretend Web NFC |
| `tools` | build and test scripts |

[HANDOFF.md](HANDOFF.md) is for whoever works on the extension.

## Support

GMNFC is free, also in games that you sell (see the licence). If it helps your game, you can support Kaguva Games
on Ko-fi: https://ko-fi.com/kaguva. Tips pay for new extensions and test devices. They are never required.

## Licence

Free to use, also in games you sell: see [LICENSE](LICENSE). Credit line: **Uses GMNFC by Kaguva Games**. Software of others:
[LICENSE-THIRD-PARTY.txt](LICENSE-THIRD-PARTY.txt).
