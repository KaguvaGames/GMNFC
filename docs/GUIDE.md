# GMNFC guide

- [How it works](#how-it-works)
- [Set-up](#set-up)
- [Scanning](#scanning)
- [Records](#records)
- [Writing](#writing)
- [Read-only for ever](#read-only-for-ever)
- [Pages](#pages)
- [Starting the game from a tag](#starting-the-game-from-a-tag)
- [Sharing with another phone](#sharing-with-another-phone)
- [The pretend reader](#the-pretend-reader)
- [What to trust](#what-to-trust)
- [Errors](#errors)
- [Which tags to buy](#which-tags-to-buy)
- [Platform notes](#platform-notes)

## How it works

An NFC tag is a small chip without a battery, in a sticker, a card or the foot of a figure. The phone powers it from 1 to 4 cm away. A
tag has an **id** and a little memory: about 140 bytes on an NTAG213, 490 on an NTAG215, 870 on an NTAG216. The memory holds a
**message**, which is a list of **records**: texts, web links, or data of your game. The format is called NDEF, and every phone
understands it.

Every function that talks to a tag takes a callback. It is called **exactly once**, always in a later frame, with a result struct:

| Field | |
|---|---|
| `success` | true when it worked |
| `error`, `error_name` | an `NFCError`, and its name |
| `message` | what went wrong, in English |
| `tag` | the tag |
| `verified` | the data was read back and is the same |
| `records`, `bytes` | what was read |

These functions also return the `NFCError` at once: `NFCError.Ok` means that the request runs. One request runs at a time.

## Set-up

Copy the extensions `GMNFC` and `ExtensionCore`, and the scripts `GMNFC_API`, `GMNFC_functions`, `GMNFC_ndef`, `GMNFC_type2`,
`GMNFC_simulator`, `ExtensionCore_api` and `ExtensionCore_exports` into your project.

| Extension option | |
|---|---|
| Start the game from tags (Android) | see [Starting the game from a tag](#starting-the-game-from-a-tag) |
| Start: your domain, your type (Android) | the two halves of the name in `nfc_record_data("example.com:creature", ...)` |
| Share a message with other phones (Android) | see [Sharing with another phone](#sharing-with-another-phone) |
| Only for phones with NFC (Android) | Google Play then hides the game from other phones |
| Use NFC on iPhone | writes the entitlement and the text below. **Off by default**: a game without the capability can't be signed |
| Why the game uses NFC (iOS) | iOS wants this text in every game that uses NFC |

**A real iPhone build needs all of these.** You do them in your own Apple developer account; a paid membership is needed.

1. On developer.apple.com, under Identifiers, open your App ID and turn on **NFC Tag Reading**.
2. Make a **new** provisioning profile for that App ID. An old one doesn't have the capability.
3. In GameMaker, turn on the extension option **Use NFC on iPhone** and write your own text in **Why the game uses NFC**.
4. The extension writes the rest into the Xcode project: the entitlement `com.apple.developer.nfc.readersession.formats` with the value
   `TAG`, `NFCReaderUsageDescription`, and the NDEF application `D2760000850101` as the only ISO 7816 application to look for (so an
   iPhone can read an Android phone that shares a message). In Xcode, check that *Signing & Capabilities* shows "Near Field Communication Tag Reading".
5. An iPhone 7 or later. iPads have no NFC, and neither has the simulator.

Android needs nothing: the permission `android.permission.NFC` is in the extension, and the player is not asked.

**Linux** needs the packages `pcscd` and `libpcsclite1` for USB readers. Without them the game still runs, and `nfc_get_info().message`
says so. **macOS**: a game in the App Store's sandbox needs the entitlement `com.apple.security.smartcard`.

## Scanning

```gml
var _error = nfc_scan_start(function(_event)
{
    switch (_event.type)
    {
        case NFCEvent.TagFound:    show_debug_message(_event.tag.uid); break;
        case NFCEvent.TagLost:     break;
        case NFCEvent.ScanStopped: break;
    }
});
if (_error != NFCError.Ok) show_debug_message(nfc_error_name(_error));
```

| Function | |
|---|---|
| `nfc_get_info()` | what this device can do: `supported`, `has_reader`, `enabled`, `backend`, `shows_sheet` (iOS), `needs_press` (browsers), `tells_lost`, `can_use_pages`, `can_make_read_only`, `can_verify`, `readers`, `simulated`, `message` |
| `nfc_can_scan()` | `Ok`, `Unsupported`, `NoReader` or `Off` |
| `nfc_open_settings()` | Android: the page with the NFC switch. False elsewhere |
| `nfc_scan_start(on_event, [options])` | starts. When it returns something else than `Ok`, `on_event` is never called |
| `nfc_scan_stop([message], [failed])` | ends. iOS shows the text on the sheet, with a cross when `failed` is true |
| `nfc_is_scanning()` | |
| `nfc_get_tag()` | the tag that is there now, or `undefined` |
| `nfc_set_message(text)` | iOS: another text while the sheet is open |

Options: `message` (the text of the iOS sheet), `once` (stop after the first tag), `sound` (Android's own beep, true), `presence_ms` (how
often to look whether the tag is still there, 250).

| Event | |
|---|---|
| `NFCEvent.TagFound` | `event.tag`. Its message is read already |
| `NFCEvent.TagLost` | `event.tag`. Browsers can't tell this |
| `NFCEvent.TagRefused` | a card that this extension leaves alone: see [What to trust](#what-to-trust). `event.techs`: the names of its chip's kinds, such as `IsoDep,NfcA` (Android) or `ISO7816` (iPhone); empty elsewhere |
| `NFCEvent.ScanStopped` | `event.error`: `Ok` after `nfc_scan_stop()`, else `Cancelled`, `Timeout`, `NoPermission`... |
| `NFCEvent.ShareRead`, `NFCEvent.ShareStopped` | only for `nfc_share_start()`'s on_share |
| `NFCEvent.StateChanged` | NFC was switched off or on, a USB reader came or went: `event.enabled`, `event.message` |

**The tag struct**

| Field | |
|---|---|
| `uid`, `uid_is_random` | the id as hexadecimal text; some chips give a new one each time |
| `kind`, `kind_name` | an `NFCKind`: `Type2` is NTAG and MIFARE Ultralight |
| `records`, `bytes` | the message |
| `ndef_error`, `ndef_message` | `Ok`, `NotFormatted` (blank, or no NDEF tag), `Damaged`, `Protected`, `TagLost` |
| `has_ndef`, `is_blank`, `writable`, `can_make_read_only` | |
| `capacity` | the longest message that fits, in bytes. 0: not known (browsers) |
| `has_pages`, `first_page`, `last_page` | see [Pages](#pages) |
| `present`, `simulated` | |

On an iPhone the system's sheet covers part of the game and the scan ends after about 60 seconds, so start it from a button, use
`once: true` where one tag is enough, and stop when you have what you need. In a browser, `nfc_scan_start()` must run in the press of a
button. On Android and with USB readers the scan can stay on for the whole game.

## Records

| Function | makes |
|---|---|
| `nfc_record_text(text, [lang])` | a text for people |
| `nfc_record_uri(uri)` | a link: `https://`, `tel:`, `mailto:`, or your own scheme |
| `nfc_record_data(name, data)` | data of your game. The name is `"yourdomain.com:something"`; data is a text, a struct or array (stored as JSON), or `{ bytes: [...] }` |
| `nfc_record_mime(type, data)` | the same with a MIME type |
| `nfc_record_poster(uri, title, [lang])` | a link with a title |
| `nfc_record_android_app(package)` | Android opens this app, or its page in Google Play. Put it last |
| `nfc_record_raw(tnf, type_name, bytes, [id])` | anything else |

Memory is small, so use short field names and whole numbers in data records: GameMaker writes 0.05 as `0.050000000000000003`.

A wrong argument throws an error at once, so you notice it while you write the game.

Every record has `kind` (`"text"`, `"uri"`, `"data"`, `"mime"`, `"poster"`, `"android_app"`, `"empty"`, `"unknown"`), `type_name`, `text`,
`lang`, `uri`, `title`, `records` (inside a poster), `record_id`, `tnf` and `payload` (the bytes).

| Function | |
|---|---|
| `nfc_records_find(records, kind, [type_name])` | the first record of that kind, or `undefined` |
| `nfc_record_get_json(record)` | the struct or array in a data or mime record, or `undefined` |
| `nfc_uri_is_web(uri)` | true for a plain http or https link |
| `nfc_ndef_size(records)` | how many bytes a message needs: compare it with `tag.capacity` |
| `nfc_ndef_encode(records)`, `nfc_ndef_decode(bytes)` | bytes and back. Decode gives `{ success, error, message, records }` and never throws for damaged data |
| `nfc_text_to_bytes`, `nfc_bytes_to_text`, `nfc_bytes_to_hex`, `nfc_hex_to_bytes` | |

## Writing

```gml
nfc_ndef_write(tag, [
    nfc_record_data("example.com:creature", { nick: "Momo", level: 5 }),
    nfc_record_uri("https://example.com/momo")          // for phones without your game
], function(_r)
{
    if (_r.success) show_debug_message(_r.verified ? "saved, and read back" : "saved");
    else show_debug_message(_r.message);
});
```

| Function | |
|---|---|
| `nfc_ndef_write(tag, records, callback, [options])` | writes over the old message. Too long: `TooBig`, and nothing is written |
| `nfc_ndef_erase(tag, callback)` | writes the empty message |
| `nfc_ndef_read(tag, callback)` | reads again. Not in browsers |

Options: `verify` (read back and compare, true; browsers can't) and `format` (prepare a blank tag first, false: this can't be undone).

Tell the player to hold still: writing takes up to a second. When the tag goes away half-way you get `TagLost`. With a USB reader the
extension writes the length last, so the tag then has its old message or none, never a broken one. Phones do this work themselves.
**Keep a copy in the save file** until `success` is true.

## Read-only for ever

```gml
show_text(nfc_read_only_warning());                      // first tell the player what happens, and wait for a clear yes
nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, callback);
```

This locks the chip itself. **Nobody can ever change or erase the tag again: not you, not this extension, no app.** Without the words
in `NFC_CONFIRM_PERMANENT` nothing happens, and you get `NotConfirmed`. Write and check the message first.

With a USB reader the lock takes three steps. If the tag goes away between them, part of it is locked: hold it there and call the
function again.

## Pages

NTAG21x and MIFARE Ultralight tags can also be used as plain memory, in pages of 4 bytes.

| Function | |
|---|---|
| `nfc_pages_read(tag, first, count, callback)` | `result.bytes` |
| `nfc_pages_write(tag, first, bytes, callback)` | writes, reads back and compares. Only `tag.first_page` to `tag.last_page` |

The pages with the id, the locks, the settings and the password are refused, because a mistake there is for ever. Writing pages
overwrites the message; most games don't need this.

## Starting the game from a tag

Android only. Turn on **Start the game from tags**, fill in the domain and type, and write `nfc_record_data("example.com:creature", ...)`
as the **first** record of the tag. In the first room:

```gml
nfc_launch_listen(function(_tag) { show_debug_message(_tag.records[0].text); });
```

The function is called when a tag started the game, and when a tag is held to the phone while the game is open but not scanning. The tag
struct has the message only: to write, scan and hold the tag there again. Any app can start your game with a made-up tag, so check it
like every tag.

On an iPhone a tag with a web link can open your game through Apple's universal links; that needs a website and is not part of this extension.

## Sharing with another phone

Android only, with the extension option **Share a message with other phones**. The phone then shows the game's own message, and another
phone (an iPhone, or an Android phone) reads it like a tag: hold the backs together.

```gml
var _error = nfc_share_start([nfc_record_data("example.com:gift", { item: "sword" })], function(_e)
{
    if (_e.type == NFCEvent.ShareRead) show_debug_message("the other phone has it");
});
// later
nfc_share_stop();
```

| Function | |
|---|---|
| `nfc_share_start(records, on_share)` | `Ok`, or `Unsupported` (not Android, or the option is off), `NoReader`, `Off`, `Busy` (a scan runs), `TooBig` (over 1024 bytes) |
| `nfc_share_stop()`, `nfc_is_sharing()` | on_share gets `ShareStopped` |
| `nfc_get_info().can_share` | true on Android phones that can, with the option on |

- It is read-only: the other phone can't write.
- It shows only the NDEF application of NFC Forum Type 4 tags (`D2760000850101`), never a payment or other card application. It never
  copies a tag or an id: Android gives the other phone a new random id each time.
- The screen must be on and unlocked, with the game in front. While it shares, the phone can't scan (`Busy`).
- iPhones can't share this way (Apple allows it only to some apps in some countries), so it goes from Android to any phone.
- The pretend reader can share too, in style `"phone"`: `nfc_simulator_read_share()` reads it as another phone would.
- Tried on 2026-12-23: a Pixel 9 shared, an iPhone 13 read both records. Before the game shares (or when it is not in front), the phone's
  wallet answers instead: the iPhone refuses that card and keeps looking. Hold the phones together for 2 or 3 seconds.
- To see what the other phone asks for, set `global.__nfc_share_trace = true` before `nfc_share_start`: every command and answer is
  logged in hex (Android's log, tag `yoyo`). It's off by default; the log holds only your own message.

## The pretend reader

For work without a phone or a tag, on every platform, and for tests of your own:

```gml
nfc_simulator_start();                                   // "reader", "phone" or "browser"
var _figure = nfc_simulator_tag("NTAG215", { records: [nfc_record_text("Hello")] });
nfc_scan_start(on_event);
nfc_simulator_tap(_figure);                              // on_event gets TagFound some frames later
nfc_simulator_take_away();
nfc_simulator_stop();
```

| Function | |
|---|---|
| `nfc_simulator_start([style])` | `"reader"`: page by page, like a USB reader. `"phone"`: whole messages. `"browser"`: no reading back, no TagLost |
| `nfc_simulator_tag(kind, [options])` | `"NTAG213"`, `"NTAG215"`, `"NTAG216"`, `"ULTRALIGHT"`, `"OTHER"`, or the refused `"BANK CARD"`, `"PASSPORT"`, `"TRANSPORT CARD"` |
| `nfc_simulator_tap(sim_tag)`, `nfc_simulator_take_away()` | |
| `nfc_simulator_look(sim_tag)` | what is on the pretend tag |
| `nfc_simulator_set_enabled(enabled, [has_reader])` | plays the NFC switch and the USB plug |
| `nfc_simulator_read_share()` | another pretend phone reads what `nfc_share_start()` shows: `{ success, records }`, or undefined |
| `nfc_simulator_is_running()`, `nfc_simulator_stop()` | |

Options of a tag: `records` or `bytes`, `uid`, `blank`, `read_only`, `password`, `damaged` (true, or bytes to put at page 4), `break_after` (the
tag goes away after so many written pages), `wrong_write` (it forgets one page).

## What to trust

- **A tag's id proves nothing.** Cheap chips can be bought that take any id. Never use it alone to unlock something that was paid for, to
  sign a player in, or to open a door.
- **The content can be copied and changed** by anyone with a phone. That is part of the fun with figures, but check every value: is it a
  number, is it in range, is the name short enough? `load_creature` in the demo shows how. For things worth money, keep the truth on
  your server.
- **Links from tags** are written by strangers. Show the link and open it only after a press; `nfc_uri_is_web()` sorts out everything that
  is not a web page.
- **Don't store personal data** on a tag: everybody can read it.

**Left out on purpose, and refused:** payment cards, identity documents, access and transport cards; copying tags or their ids; breaking
or guessing keys and passwords. Such a card gives `NFCEvent.TagRefused` with only the names of its chip's kinds (`event.techs`), which the phone knows before anything is asked: the game does not hear its id, and nothing is sent to the card for it. The phone itself only asks whether the card holds an NDEF message, as for every tag. Cards of these
families that hold an ordinary NDEF message are read on phones like any other tag. A browser can't tell such cards from tags without
NDEF, so there both give `TagRefused`.

## Errors

| `NFCError` | |
|---|---|
| `Unsupported` | this platform, browser or tag can't do it |
| `NoReader`, `Off` | no NFC in the device or no USB reader; NFC is switched off |
| `NoPermission`, `NeedsPress` | the player or system said no; browsers: call it from a press |
| `Busy`, `NotScanning` | a request or scan runs already; no scan runs |
| `TagLost` | the tag was taken away |
| `NotFormatted`, `Damaged` | blank or no NDEF tag; what is there makes no sense (writing repairs it) |
| `TooBig`, `ReadOnly`, `Protected` | too long; locked for ever; asks for a password |
| `InvalidArgument`, `NotConfirmed` | |
| `Refused` | a card or page that this extension leaves alone |
| `Cancelled`, `Timeout` | the player closed the sheet or the scan was stopped; iOS ends a scan after about 60 seconds |
| `VerifyFailed` | the tag holds something else than was written: write again |
| `IOError` | the radio or reader failed: try again |

`nfc_error_name(error)` and `nfc_kind_name(kind)` give names.

## Which tags to buy

**NTAG213, NTAG215 or NTAG216** work with every phone and most readers. On metal, buy "on-metal" stickers. For USB, a reader that speaks
PC/SC for contactless cards. Avoid MIFARE Classic: many phones and all iPhones can't read it, and this extension refuses it when it holds no NDEF.

## Platform notes

| | Android | iPhone | Chrome on Android | USB reader |
|---|---|---|---|---|
| Read and write messages | yes | yes | yes | NTAG, Ultralight |
| Tag lost | yes | yes | no | yes |
| Read back after writing | yes | yes | no | yes |
| Pages | yes | yes | no | yes |
| Read-only for ever | yes | yes | Chrome 100 and later | NTAG21x, Ultralight |
| Prepare a blank tag | yes | Ultralight, NTAG | by the browser | Ultralight, NTAG |
| Start the game | yes | no | no | no |

- **Browsers:** only Chrome on Android, over https, and not inside another page's frame. Game portals show games in a frame, so NFC doesn't
  work there.
- **Android** stops scanning while the game is in the background and starts again when it comes back.
- **iPhone:** the entitlement and the text go into the project only when you use the option. Without it `nfc_get_info().message` tells you to turn it on.
