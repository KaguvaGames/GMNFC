# GMNFC: notes for whoever works on it

## How it is built

- **Public API, NDEF, tag memory, pretend reader: GML** (`scripts/GMNFC_*`). The native part is thin, so nearly all of the code runs
  in the self-test on every platform.
- **Native layer:** `extensions/GMNFC/source/spec.gmidl`, 9 private functions `__nfc_sdk_*`. One listener gets JSON texts: tags, lost
  tags, answers. The contract is written in the spec.
  - `src/native/nfc_reader.cpp`: the USB readers' worker thread. It talks to a `Backend`: `nfc_pcsc.cpp` (the real one) or the
    pretend one in `tests/native/test_reader.cpp`.
  - `src/ios/GMNFC_ios.mm`: `NFCTagReaderSession`. `AndroidSource/Java/GMNFC.java`: reader mode.
- **HTML5:** `GMNFC.js` by hand (extgen has no web target). Its events wait in a list that `__nfc_web_step()` empties every frame.
- `GMNFC_type2.gml` reads and writes tags page by page: for USB readers, for blank tags on phones, and in the pretend reader.

## Working on it

1. Change `spec.gmidl` or `src/`, then `tools/extgen_on_mac.sh`: runs extgen on a Mac, copies the result back, applies
   `patch_extcore_web.pl` and `make_ext_yy.py`. extgen writes empty files for Java and iOS only when they are missing.
2. Options, manifest, property list, files per platform: `tools/make_ext_yy.py`. Project and script files: `tools/gen_demo_yy.py`.
   Never `gm-cli resourcetool`.
3. `tools/build_natives.sh windows|linux|mac|ios` builds the libraries and runs the native test.
4. Tests: `tools/windows/on_other_pc.sh`, `tools/mac/run_mac.sh`, `tools/mac/ios_build.sh` + `run_simulator.sh`,
   `tools/web/run_web.sh` or `run_web_pc.sh`, `tools/android/on_other_pc.sh` + `run_emulator.sh`, `tools/linux/virtual_tag.sh`,
   `node tests/web/test_js.mjs`.

## Things that are easy to get wrong

- **Never test `nfc_make_read_only` or `GMNFC_AUTOTEST=card` with a tag you want to keep.** Lock bits only go from 0 to 1. The lock
  bytes in `__nfc_t2_locks` are from NXP's data sheet (rev 3.2, 8.5.3): bits marked RFUI must stay 0.
- **Sharing (`nfc_share_start`, Android, option "Share a message with other phones"):** `GMNFCType4.java` answers the reader's commands
  (laptop test: `tests/android/type4_test.sh`), `GMNFCShare.java` is the HCE service, `res/xml/gmnfc_share.xml` lists only `D2760000850101`.
  Two-phone test (no self-test): a build with the option on shares at once for 180 s; an iPhone started with `GMNFC_AUTOTEST=p2p`
  looks at once for 180 s, reopening Apple's sheet. Both log clock times. Passed on 2026-12-23 (Pixel 9 to iPhone 13). The cause of
  the first failures: iOS refuses a capability container with MLc 0000 (the spec allows 0001-FFFF).
- **After the self-test, on a real reader, the autotest waits 120 s for one card or tag** and logs only what it is (`DISCOVER ...`): for a
  refused card only its chip's kinds, for a tag its kind and size, never an id; nothing is written. `GMNFC_AUTOTEST=nodiscover` skips it.
- The order of a write (`__nfc_t2_write`): first the length 0, then the data, last the real length. The self-test pulls the tag away after
  every page; a changed order fails there.
- An NTAG213 comes with a lock-control block at page 4. It stays; the message begins behind it. That is why 137 bytes fit, not 142.
- The refusal of bank cards and the like is decided before anything is read: `classify()` (USB, from the reader's ATR), `refused()` (Java),
  `opened:` (iOS). Keep new kinds of cards refused unless they are plain memory tags.
- After a refused command many USB readers need a new connection (`Worker::command`).
- Core NFC: without `NFCReaderUsageDescription` iOS closes the game when a scan starts, so `__nfc_sdk_info` says "not supported" then.
- iOS: `initWithPollingOption` is marked deprecated in the newest SDK, but works from iOS 13 on.
- GameMaker writes whole numbers as `4.0` in JSON on most platforms, `4` on the web: `__nfc_short_json` makes them the same.
- The checksum `NFC_TEST_SUM` changes when a test that adds to it changes; it must be the same on every platform.
- On HTML5, `array_equals()` finds equal bytes different when one of them came out of a bit operator (a 64-bit number is an object there): use
  `__nfc_same_bytes`. And `buffer_base64_decode()` gives nothing there for 4 letters: use `__nfc_from_base64`.

## The first test with a real phone and tag (not done yet)

You need an Android phone with NFC and two or three NTAG213/215 stickers. The demo's APK: `tools/android/build_android.ps1`; with the option
"Start the game from tags" on and the domain `kaguva.com`, step 6 works too.

1. Start the demo, press "Scan": the first line shows the reader. Switch NFC off in the phone's settings and on again: the demo says so.
2. Hold a new sticker there: "blank" or an empty tag. Press "Put a creature on it", hold still: "saved". The creature is still there on the next scan.
3. Press "Feed: level up" and pull the sticker away at once: "the tag was taken away". Scan again: the old or the new level, never garbage. If the
   phone left it damaged, writing again repairs it.
4. Write a link, leave the demo, hold the sticker to the phone: Android opens the link.
5. Hold a bank card there: refused, and nothing about it is shown.
6. Put a creature on it, close the demo, hold the sticker there: the demo starts with the creature.
7. Only with a sticker you can lose: "Make read-only...". After it every write says "read-only".

iPhone: first the four steps in the guide's set-up. Look at the texts on the system's sheet, the end after 60 seconds, and Cancel.
