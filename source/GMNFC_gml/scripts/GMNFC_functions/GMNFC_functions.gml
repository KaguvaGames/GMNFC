// GMNFC: NFC tags for GameMaker. These are the functions for games.
//   Android: the phone's NFC (reader mode)     iOS: Core NFC, with the system's sheet
//   HTML5: Web NFC, Chrome on Android only      Windows, macOS, Linux: USB readers through PC/SC
//   everywhere: a pretend reader (script GMNFC_simulator), for tests and for work without a phone
// On purpose there is nothing here for payment cards, identity documents, access or transport cards, for copying tags
// or their ids, or for breaking keys: such cards are refused (NFCEvent.TagRefused). A game may show its own message to
// another phone (nfc_share_start, Android): only the NDEF application, with a random id that Android picks.

#macro NFC_VERSION "1.0.0"
/// nfc_make_read_only() only works with this text: write it out where the player has said yes
#macro NFC_CONFIRM_PERMANENT "THIS CAN NEVER BE UNDONE"

enum NFCError
{
    Ok = 0,
    Unsupported = -1,      // this platform, browser or tag can't do it
    NoReader = -2,         // the device has no NFC, or no USB reader is connected
    Off = -3,              // NFC is switched off in the phone's settings
    NoPermission = -4,     // the player or the system said no
    NeedsPress = -5,       // browsers: call it from a press of the player
    Busy = -6,             // another request is running
    NotScanning = -7,      // call nfc_scan_start() first
    TagLost = -8,          // the tag was taken away
    NotFormatted = -9,     // the tag is blank or can't hold NDEF
    TooBig = -10,          // the message doesn't fit
    ReadOnly = -11,
    Protected = -12,       // the tag asks for a password
    Damaged = -13,         // what is on the tag makes no sense
    InvalidArgument = -14,
    NotConfirmed = -15,    // nfc_make_read_only() without NFC_CONFIRM_PERMANENT
    Refused = -16,         // a kind of card or a page that this extension leaves alone
    Cancelled = -17,       // the player closed the sheet, or the scan was stopped
    Timeout = -18,         // iOS ends a scan after 60 seconds
    VerifyFailed = -19,    // reading back gave something else than was written
    IOError = -20,         // the radio or the reader failed: try again
    Unknown = -99
}

enum NFCEvent
{
    TagFound = 0,          // event.tag, already read
    TagLost = 1,           // event.tag. Browsers can't tell
    TagRefused = 2,        // a payment, identity, access or transport card, or one of an unknown kind
    ScanStopped = 3,       // event.error says why: Ok after nfc_scan_stop(), Cancelled, Timeout...
    StateChanged = 4,      // NFC was switched on or off, a USB reader came or went: event.enabled, event.message
    ShareRead = 5,         // nfc_share_start(): another phone read the whole message
    ShareStopped = 6       // nfc_share_start(): the message is no longer shown. event.error says why
}

enum NFCKind
{
    Unknown = 0,
    Type1 = 1,             // Topaz
    Type2 = 2,             // NTAG213/215/216, MIFARE Ultralight: most stickers, cards and figures
    Type3 = 3,             // FeliCa with NDEF
    Type4 = 4,             // DESFire or NTAG 424 with NDEF
    Type5 = 5,             // ISO 15693, ICODE
    Classic = 6            // MIFARE Classic with NDEF
}

// ------------------------------------------------------------------------------------------------------------- inside

/// @ignore
function __nfc()
{
    static _s = { sim: false, listening: false, scanning: false, on_event: undefined, on_launch: undefined, once: false, tag: undefined,
        opening: false, lost_waits: false, job: undefined, numbers: 0, waiting: [], outbox: [], outbox_on: false, web_pump: undefined, simulator: undefined,
        sharing: false, on_share: undefined };
    return _s;
}

/// "sim", "web", "native" or "" (consoles and other platforms)
/// @ignore
function __nfc_driver()
{
    if (__nfc().sim) return "sim";
    if (os_browser != browser_not_a_browser) return "web";
    switch (os_type)
    {
        case os_windows: case os_macosx: case os_linux: case os_android: case os_ios: return "native";
    }
    return "";
}

/// Calls of the game's functions: in order, always in a later frame than the request
/// @ignore
function __nfc_post(_f, _value)
{
    if (is_undefined(_f)) return;
    array_push(__nfc().outbox, [_f, _value]);
    __nfc_outbox_later();
}
/// @ignore
function __nfc_outbox_later()
{
    var _s = __nfc();
    if (_s.outbox_on) return;
    _s.outbox_on = true;
    call_later(1, time_source_units_frames, __nfc_outbox_send);
}
/// @ignore
function __nfc_outbox_send()
{
    var _s = __nfc();
    _s.outbox_on = false;
    var _n = array_length(_s.outbox);
    for (var _i = 0; _i < _n; _i++)
    {
        if (array_length(_s.outbox) == 0) return;
        var _o = _s.outbox[0];
        array_delete(_s.outbox, 0, 1);
        if (array_length(_s.outbox) > 0) __nfc_outbox_later(); // also when the game's function throws
        var _f = _o[0];
        _f(_o[1]);
    }
}

/// @ignore
function __nfc_result(_error, _message = "", _tag = undefined)
{
    return { success: _error == NFCError.Ok, error: _error, error_name: nfc_error_name(_error), message: _message, tag: _tag,
        verified: false, records: [], bytes: [] };
}

/// @ignore
function __nfc_need_function(_f, _where)
{
    if (!is_undefined(_f) && !is_callable(_f)) throw $"GMNFC: {_where}: the callback is not a function";
}

/// One request to the phone, reader, browser or simulator. _done({ error, message, bytes }) is called once.
/// @ignore
function __nfc_request(_op, _tag, _first, _count, _bytes, _format, _done)
{
    var _s = __nfc();
    if (!_s.scanning) { _done({ error: NFCError.Cancelled, message: "the scan was stopped", bytes: [] }); return; }
    if (!_tag.present) { _done({ error: NFCError.TagLost, message: "the tag was taken away", bytes: [] }); return; }
    _s.numbers += 1;
    var _id = _s.numbers;
    array_push(_s.waiting, { number: _id, done: _done });
    var _data = __nfc_to_base64(_bytes);
    switch (__nfc_driver())
    {
        case "sim": __nfc_sim_request(_id, _op, _tag.handle, _first, _count, _data, _format); break;
        case "web": __nfc_web_request(_id, _op, _tag.handle, _data); break;
        case "native": __nfc_sdk_request(_id, _op, _tag.handle, _first, _count, _data, _format); break;
        default: __nfc_answer(_id, NFCError.Unsupported, "not supported here", ""); break;
    }
}
/// @ignore
function __nfc_answer(_id, _error, _message, _data)
{
    var _w = __nfc().waiting;
    for (var _i = 0; _i < array_length(_w); _i++)
    {
        if (_w[_i].number != _id) continue;
        var _done = _w[_i].done;
        array_delete(_w, _i, 1);
        _done({ error: _error, message: _message, bytes: __nfc_from_base64(_data) });
        return;
    }
}
/// @ignore
function __nfc_answer_all(_error, _message)
{
    var _s = __nfc();
    var _w = _s.waiting;
    _s.waiting = [];
    for (var _i = 0; _i < array_length(_w); _i++)
    {
        var _done = _w[_i].done;
        _done({ error: _error, message: _message, bytes: [] });
    }
}

/// What the phone, reader or browser tells: JSON text
/// @ignore
function __nfc_on_text(_text)
{
    var _e = undefined;
    try { _e = json_parse(_text); }
    catch (_x) { show_debug_message("GMNFC: an event could not be read"); return; }
    __nfc_on_event(_e);
}

/// @ignore
function __nfc_on_event(_e)
{
    var _s = __nfc();
    switch (_e.what)
    {
        case "answer": __nfc_answer(_e.number, _e.error, _e.message, _e.data); break;
        case "tag": if (_s.scanning) __nfc_tag_found(_e); break;
        case "lost": __nfc_tag_lost(_e.tag); break;
        case "refused":
            if (!_s.scanning) break;
            var _r = __nfc_make_event(NFCEvent.TagRefused, NFCError.Refused, __nfc_refused_text());
            _r.techs = _e[$ "techs"] ?? "";
            __nfc_post(_s.on_event, _r);
            break;
        case "stopped": __nfc_ended(_e.error, _e.message); break;
        case "shared": if (_s.sharing) __nfc_post(_s.on_share, __nfc_make_event(NFCEvent.ShareRead, NFCError.Ok, "another phone read the message")); break;
        case "share_stopped": __nfc_share_ended(_e.error, _e.message); break;
        case "state":
            if (!_s.scanning) break;
            var _o = __nfc_make_event(NFCEvent.StateChanged, NFCError.Ok, _e.message);
            _o.enabled = _e.enabled;
            __nfc_post(_s.on_event, _o);
            break;
        case "launch": __nfc_post(_s.on_launch, __nfc_launch_tag(_e)); break;
    }
}

/// @ignore
function __nfc_refused_text() { return "This looks like a card for payments, identity, doors or travel. This game does not read those."; }

/// @ignore
function __nfc_make_event(_type, _error, _message, _tag = undefined)
{
    return { type: _type, error: _error, error_name: nfc_error_name(_error), message: _message, tag: _tag, enabled: true, techs: "" };
}
/// @ignore
function __nfc_tell(_type, _error, _message, _tag = undefined) { __nfc_post(__nfc().on_event, __nfc_make_event(_type, _error, _message, _tag)); }

/// @ignore
function __nfc_new_tag(_e)
{
    var _uid = _e.uid;
    return {
        handle: _e.tag, uid: _uid,
        // some chips invent a new id every time; those ids begin with 08 and have 4 bytes
        uid_is_random: string_length(_uid) == 8 && string_copy(_uid, 1, 2) == "08",
        kind: _e.kind, kind_name: nfc_kind_name(_e.kind),
        present: true, simulated: __nfc().sim,
        has_ndef: _e.ndef == "ndef", is_blank: _e.ndef == "blank",
        records: [], bytes: [], ndef_error: NFCError.Ok, ndef_message: "",
        capacity: _e.capacity, writable: _e.writable, can_make_read_only: _e.can_lock,
        has_pages: _e.pages, first_page: 4, last_page: _e.pages ? 15 : -1,
        by_pages: false
    };
}
/// @ignore
function __nfc_tag_content(_tag, _error, _message, _bytes)
{
    _tag.bytes = _bytes;
    _tag.records = [];
    _tag.ndef_error = _error;
    _tag.ndef_message = _message;
    if (_error != NFCError.Ok) return;
    var _d = __nfc_decode(_bytes, 0);
    _tag.records = _d.records;
    _tag.ndef_error = _d.error;
    _tag.ndef_message = _d.message;
}
/// @ignore
function __nfc_tag_from_pages(_tag, _r)
{
    _tag.by_pages = true;
    _tag.has_ndef = _r.state == "ndef";
    _tag.is_blank = _r.state == "blank";
    _tag.writable = _r.writable && _r.state != "none";
    _tag.capacity = _r.capacity;
    _tag.can_make_read_only = _tag.has_ndef && !is_undefined(__nfc_t2_locks(_r.cc[2]));
    if (_r.area > 0) _tag.last_page = 3 + _r.area div 4;
    if (_r.state == "none" && _r.error == NFCError.Ok) __nfc_tag_content(_tag, NFCError.NotFormatted, "this tag can't hold NDEF messages", []);
    else if (_r.state == "blank") __nfc_tag_content(_tag, NFCError.NotFormatted, "the tag is blank", []);
    else __nfc_tag_content(_tag, _r.error, _r.message, _r.bytes);
}

/// @ignore
function __nfc_tag_found(_e)
{
    var _s = __nfc();
    if (!is_undefined(_s.tag)) __nfc_tag_lost(_s.tag.handle);
    var _tag = __nfc_new_tag(_e);
    _s.tag = _tag;
    _s.opening = true;
    _s.lost_waits = false;
    if (_e.has_data) { __nfc_tag_content(_tag, _e.error, _e.message, __nfc_from_base64(_e.data)); __nfc_tag_ready(_tag); return; }
    if (_tag.has_ndef)
    {
        __nfc_request("read", _tag, 0, 0, [], false, method({ tag: _tag }, function(_r)
        {
            __nfc_tag_content(tag, _r.error, _r.message, _r.bytes);
            if (tag.has_pages && tag.capacity > 0) tag.last_page = max(15, 3 + (tag.capacity + ((tag.capacity > 254) ? 4 : 2)) div 4);
            __nfc_tag_ready(tag);
        }));
        return;
    }
    if (_tag.has_pages)
    {
        __nfc_t2_read(_tag, method({ tag: _tag }, function(_r) { __nfc_tag_from_pages(tag, _r); __nfc_tag_ready(tag); }));
        return;
    }
    __nfc_tag_content(_tag, NFCError.NotFormatted, _tag.is_blank ? "the tag is blank" : "this tag can't hold NDEF messages", []);
    __nfc_tag_ready(_tag);
}
/// @ignore
function __nfc_tag_ready(_tag)
{
    var _s = __nfc();
    if (_s.tag != _tag || !_s.scanning) return;
    _s.opening = false;
    __nfc_tell(NFCEvent.TagFound, NFCError.Ok, "", _tag);
    if (_s.lost_waits)
    {
        _s.lost_waits = false;
        _s.tag = undefined;
        __nfc_tell(NFCEvent.TagLost, NFCError.Ok, "", _tag);
    }
    if (_s.once) nfc_scan_stop();
}
/// @ignore
function __nfc_tag_lost(_handle)
{
    var _s = __nfc();
    if (is_undefined(_s.tag) || _s.tag.handle != _handle) return;
    var _tag = _s.tag;
    _tag.present = false;
    if (_s.opening) _s.lost_waits = true; // first TagFound, then TagLost
    __nfc_answer_all(NFCError.TagLost, "the tag was taken away");
    if (!_s.opening && _s.tag == _tag)
    {
        _s.tag = undefined;
        __nfc_tell(NFCEvent.TagLost, NFCError.Ok, "", _tag);
    }
}
/// The scan is over, whoever ended it
/// @ignore
function __nfc_ended(_error, _message)
{
    var _s = __nfc();
    if (!_s.scanning) return;
    _s.scanning = false;
    _s.opening = false;
    _s.lost_waits = false;
    if (!is_undefined(_s.tag)) _s.tag.present = false;
    _s.tag = undefined;
    __nfc_answer_all((_error == NFCError.Ok) ? NFCError.Cancelled : _error, (_message == "") ? "the scan was stopped" : _message);
    __nfc_tell(NFCEvent.ScanStopped, _error, _message);
    _s.on_event = undefined;
    if (!is_undefined(_s.web_pump)) { time_source_destroy(_s.web_pump); _s.web_pump = undefined; }
}

/// @ignore
function __nfc_listen()
{
    var _s = __nfc();
    if (_s.listening) return;
    _s.listening = true;
    __nfc_sdk_listen(__nfc_on_text);
}

/// @ignore
function __nfc_web_step()
{
    repeat (64) // browsers: the events since the last frame
    {
        var _t = __nfc_web_take();
        if (!is_string(_t) || _t == "") return;
        __nfc_on_text(_t);
        if (is_undefined(__nfc().web_pump)) return;
    }
}

// --------------------------------------------------------------------------------------------------- what is there

/// @returns {String}
function nfc_get_version() { return NFC_VERSION; }

/// What this device can do now. Cheap, but not for every step
/// @returns {Struct}
function nfc_get_info()
{
    var _i = { supported: false, has_reader: false, enabled: false, backend: "none", shows_sheet: false, needs_press: false, tells_lost: false,
        can_use_pages: false, can_make_read_only: false, can_verify: false, can_share: false, readers: [], simulated: __nfc().sim, message: "NFC is not supported on this platform" };
    var _text = "";
    switch (__nfc_driver())
    {
        case "sim": _text = __nfc_sim_info(); break;
        case "web": _text = __nfc_web_info(); break;
        case "native": _text = __nfc_sdk_info(); break;
    }
    if (!is_string(_text) || _text == "") return _i;
    var _r = undefined;
    try { _r = json_parse(_text); }
    catch (_e) { return _i; }
    _i.supported = _r.supported; _i.has_reader = _r.has_reader; _i.enabled = _r.enabled; _i.backend = _r.backend;
    _i.shows_sheet = _r.shows_sheet; _i.needs_press = _r.needs_press; _i.tells_lost = _r.tells_lost; _i.can_use_pages = _r.can_use_pages;
    _i.can_make_read_only = _r.can_make_read_only; _i.can_verify = _r.can_verify; _i.readers = _r.readers; _i.message = _r.message;
    _i.can_share = _r[$ "can_share"] ?? false;
    return _i;
}

/// Ok when a scan can start now, else the reason: Unsupported, NoReader or Off
/// @returns {Real}
function nfc_can_scan()
{
    var _i = nfc_get_info();
    if (!_i.supported) return NFCError.Unsupported;
    if (!_i.has_reader) return NFCError.NoReader;
    return _i.enabled ? NFCError.Ok : NFCError.Off;
}

/// Android: opens the page of the settings with the NFC switch. False elsewhere
/// @returns {Bool}
function nfc_open_settings()
{
    if (__nfc_driver() != "native" || os_type != os_android) return false;
    return bool(__nfc_sdk_open_settings());
}

// ------------------------------------------------------------------------------------------------------- scanning

/// Waits for tags. on_event(event) is called for everything that happens: see NFCEvent.
/// @param {Function} on_event
/// @param {Struct} [options] message: text of the iOS sheet; once: stop after the first tag (default false);
///   sound: Android's own beep (default true); presence_ms: how often to look whether the tag is still there (default 250)
/// @returns {Real} NFCError.Ok, or why it did not start; then on_event is never called
function nfc_scan_start(_on_event, _options = {})
{
    if (is_undefined(_on_event) || !is_callable(_on_event)) throw "GMNFC: nfc_scan_start: on_event is not a function";
    if (!is_struct(_options)) throw "GMNFC: nfc_scan_start: the options must be a struct";
    var _s = __nfc();
    if (_s.scanning || _s.sharing) return NFCError.Busy; // a phone can't read tags while it shows a message
    var _message = string(_options[$ "message"] ?? "Hold the tag near the top of your phone");
    var _presence = clamp(real(_options[$ "presence_ms"] ?? 250), 50, 5000);
    var _once = bool(_options[$ "once"] ?? false);
    var _sound = bool(_options[$ "sound"] ?? true);
    var _error = nfc_can_scan();
    if (_error != NFCError.Ok) return _error;
    _s.once = _once;
    _s.on_event = _on_event;
    _s.scanning = true;
    switch (__nfc_driver())
    {
        case "sim": __nfc_sim_start(); break;
        case "web":
            _s.web_pump = time_source_create(time_source_global, 1, time_source_units_frames, __nfc_web_step, [], -1);
            time_source_start(_s.web_pump);
            __nfc_web_start();
            break;
        case "native":
            __nfc_listen();
            __nfc_sdk_start(_message, _sound, _presence);
            break;
    }
    return NFCError.Ok;
}

/// Ends the scan. on_event gets ScanStopped, requests that still run answer Cancelled.
/// @param {String} [message] iOS: the last text of the sheet
/// @param {Bool} [failed] iOS: show it as an error
function nfc_scan_stop(_message = "", _failed = false)
{
    if (!__nfc().scanning) return;
    switch (__nfc_driver())
    {
        case "sim": __nfc_sim_stop(); break;
        case "web": __nfc_web_stop(); break;
        case "native": __nfc_sdk_stop(string(_message), bool(_failed)); break;
    }
    __nfc_ended(NFCError.Ok, "");
}

/// @returns {Bool}
function nfc_is_scanning() { return __nfc().scanning; }

// ------------------------------------------------------------------------------------------- showing a message to phones

#macro NFC_SHARE_MAX 1024

/// Shows the game's own message to another phone, which reads it like a tag (Android: host card emulation of the NDEF
/// application only, with the extension option "Share a message with other phones"). It never copies a tag or an id:
/// Android gives the other phone a random id. Read-only; the other phone can't write. Not while a scan runs.
/// @param {Array<Struct>|Struct} records  as for nfc_ndef_write()
/// @param {Function} on_share  gets events: NFCEvent.ShareRead each time a phone read the whole message, NFCEvent.ShareStopped
/// @returns {Real} NFCError: Ok, Unsupported (not Android, or the option is off), NoReader, Off, Busy, TooBig
function nfc_share_start(_records, _on_share)
{
    if (is_struct(_records)) _records = [_records];
    var _bad = __nfc_check_records(_records);
    if (_bad != "") throw "GMNFC: nfc_share_start: " + _bad;
    if (is_undefined(_on_share) || !is_callable(_on_share)) throw "GMNFC: nfc_share_start: on_share is not a function";
    var _s = __nfc();
    if (_s.sharing || _s.scanning) return NFCError.Busy;
    var _i = nfc_get_info();
    if (!_i.can_share) return _i.has_reader ? NFCError.Unsupported : (_i.supported ? NFCError.NoReader : NFCError.Unsupported);
    if (!_i.enabled) return NFCError.Off;
    var _bytes = nfc_ndef_encode(_records);
    if (array_length(_bytes) > NFC_SHARE_MAX) return NFCError.TooBig;
    _s.sharing = true;
    _s.on_share = _on_share;
    switch (__nfc_driver())
    {
        case "sim": __nfc_sim_share(_bytes); break;
        case "native":
            __nfc_listen();
            __nfc_sdk_request(0, "share", (variable_global_exists("__nfc_share_trace") && global.__nfc_share_trace) ? 1 : 0, 0, 0, __nfc_to_base64(_bytes), false); // the demo's two-phone test logs every command
            break;
    }
    return NFCError.Ok;
}

/// Stops showing the message: on_share gets ShareStopped with Ok
function nfc_share_stop()
{
    if (!__nfc().sharing) return;
    switch (__nfc_driver())
    {
        case "sim": __nfc_sim_share(undefined); break;
        case "native": __nfc_sdk_request(0, "share_stop", 0, 0, 0, "", false); break;
    }
    __nfc_share_ended(NFCError.Ok, "");
}

/// @returns {Bool}
function nfc_is_sharing() { return __nfc().sharing; }

/// @ignore
function __nfc_share_ended(_error, _message)
{
    var _s = __nfc();
    if (!_s.sharing) return;
    _s.sharing = false;
    __nfc_post(_s.on_share, __nfc_make_event(NFCEvent.ShareStopped, _error, _message));
    _s.on_share = undefined;
}

/// The tag that is there now, or undefined
/// @returns {Struct|Undefined}
function nfc_get_tag()
{
    var _s = __nfc();
    return _s.opening ? undefined : _s.tag;
}

/// iOS: another text on the sheet while it is open
/// @param {String} text
function nfc_set_message(_text)
{
    if (__nfc().scanning && __nfc_driver() == "native") __nfc_sdk_message(string(_text));
}

// ---------------------------------------------------------------------------------------------------- one request

/// Starts a request on a tag. Returns the error, or Ok; then __nfc_finish() must be called once
/// @ignore
function __nfc_begin(_tag, _callback, _where)
{
    __nfc_need_function(_callback, _where);
    var _s = __nfc();
    if (!is_struct(_tag) || !struct_exists(_tag, "handle") || !struct_exists(_tag, "present")) return __nfc_refuse(NFCError.InvalidArgument, "that is no tag", undefined, _callback);
    if (!_s.scanning) return __nfc_refuse(NFCError.NotScanning, "no scan is running", _tag, _callback);
    if (!_tag.present) return __nfc_refuse(NFCError.TagLost, "the tag was taken away", _tag, _callback);
    if (is_undefined(_s.tag) || _s.tag != _tag) return __nfc_refuse(NFCError.TagLost, "another tag is there now", _tag, _callback);
    if (!is_undefined(_s.job)) return __nfc_refuse(NFCError.Busy, "another request is running", _tag, _callback);
    _s.job = { tag: _tag, callback: _callback };
    return NFCError.Ok;
}
/// @ignore
function __nfc_refuse(_error, _why, _tag, _callback)
{
    __nfc_post(_callback, __nfc_result(_error, _why, _tag));
    return _error;
}
/// @ignore
function __nfc_finish(_error, _message, _verified = false, _bytes = undefined)
{
    var _s = __nfc();
    var _job = _s.job;
    if (is_undefined(_job)) return _error;
    _s.job = undefined;
    var _r = __nfc_result(_error, _message, _job.tag);
    _r.verified = _verified;
    _r.records = _job.tag.records;
    _r.bytes = _bytes ?? _job.tag.bytes;
    __nfc_post(_job.callback, _r);
    return _error;
}
/// Reads the message again. _done({ error, message, bytes })
/// @ignore
function __nfc_read_bytes(_tag, _done)
{
    if (!_tag.by_pages) { __nfc_request("read", _tag, 0, 0, [], false, _done); return; }
    __nfc_t2_read(_tag, method({ tag: _tag, done: _done }, function(_r)
    {
        if (_r.error == NFCError.Ok || _r.error == NFCError.Damaged) __nfc_tag_from_pages(tag, _r);
        done({ error: _r.error, message: _r.message, bytes: _r.bytes });
    }));
}

// ---------------------------------------------------------------------------------------------------------- messages

/// Reads the message again. TagFound has it already: this is for later.
/// @param {Struct} tag
/// @param {Function} callback callback(result): result.records, and the same in tag.records
/// @returns {Real} NFCError
function nfc_ndef_read(_tag, _callback)
{
    var _error = __nfc_begin(_tag, _callback, "nfc_ndef_read");
    if (_error != NFCError.Ok) return _error;
    if (!nfc_get_info().can_verify) return __nfc_finish(NFCError.Unsupported, "browsers read a tag only when it arrives: use tag.records");
    if (!_tag.has_ndef) return __nfc_finish(NFCError.NotFormatted, _tag.is_blank ? "the tag is blank" : "this tag can't hold NDEF messages");
    __nfc_read_bytes(_tag, method({ tag: _tag }, function(_r)
    {
        __nfc_tag_content(tag, _r.error, _r.message, _r.bytes);
        __nfc_finish(tag.ndef_error, tag.ndef_message);
    }));
    return NFCError.Ok;
}

/// Writes a message over the old one, reads it back and compares.
/// @param {Struct} tag
/// @param {Array<Struct>|Struct} records
/// @param {Function} callback callback(result): result.success, result.verified
/// @param {Struct} [options] format: also prepare a blank tag (default false; can't be undone);
///   verify: read back (default true; browsers can't)
/// @returns {Real} NFCError
function nfc_ndef_write(_tag, _records, _callback, _options = {})
{
    if (is_struct(_records)) _records = [_records];
    var _bad = __nfc_check_records(_records);
    if (_bad != "") throw "GMNFC: nfc_ndef_write: " + _bad;
    if (!is_struct(_options)) throw "GMNFC: nfc_ndef_write: the options must be a struct";
    var _bytes = nfc_ndef_encode(_records);
    var _format = bool(_options[$ "format"] ?? false);
    var _verify = bool(_options[$ "verify"] ?? true);
    var _error = __nfc_begin(_tag, _callback, "nfc_ndef_write");
    if (_error != NFCError.Ok) return _error;
    if (!_tag.has_ndef && !_tag.is_blank) return __nfc_finish(NFCError.NotFormatted, "this tag can't hold NDEF messages");
    if (_tag.is_blank && !_format) return __nfc_finish(NFCError.NotFormatted, "the tag is blank: write with { format: true } to prepare it");
    if (!_tag.writable) return __nfc_finish(NFCError.ReadOnly, "the tag is read-only");
    if (_tag.capacity > 0 && array_length(_bytes) > _tag.capacity) return __nfc_finish(NFCError.TooBig, $"the message has {array_length(_bytes)} bytes, this tag holds {_tag.capacity}");
    var _job = { tag: _tag, bytes: _bytes, verify: _verify && nfc_get_info().can_verify };
    var _written = method(_job, function(_r)
    {
        if (_r.error != NFCError.Ok)
        {
            __nfc_finish(_r.error, _r.message + ((_r.error == NFCError.TagLost) ? ". The writing may be incomplete: hold the tag there again and write once more" : ""));
            return;
        }
        tag.is_blank = false;
        tag.has_ndef = true;
        if (!verify) { __nfc_tag_content(tag, NFCError.Ok, "", bytes); __nfc_finish(NFCError.Ok, "", false); return; }
        __nfc_read_bytes(tag, method(self, function(_c)
        {
            if (_c.error != NFCError.Ok) { __nfc_finish(_c.error, "written, but reading back failed: " + _c.message); return; }
            var _same = __nfc_same_bytes(_c.bytes, bytes);
            __nfc_tag_content(tag, NFCError.Ok, "", _c.bytes);
            __nfc_finish(_same ? NFCError.Ok : NFCError.VerifyFailed, _same ? "" : "the tag holds something else than was written", _same);
        }));
    });
    if (_tag.by_pages) __nfc_t2_write(_tag, _bytes, _format, _written);
    else __nfc_request("write", _tag, 0, 0, _bytes, _tag.is_blank, _written);
    return NFCError.Ok;
}

/// Empties the tag: writes the empty message
/// @param {Struct} tag
/// @param {Function} callback
/// @returns {Real} NFCError
function nfc_ndef_erase(_tag, _callback) { return nfc_ndef_write(_tag, [], _callback); }

/// The warning to show the player before nfc_make_read_only()
/// @returns {String}
function nfc_read_only_warning()
{
    return "This locks the tag for ever. Nobody can change or erase it again: not you, not this game, not any other app. This can never be undone.";
}

/// Locks the tag FOR EVER. Nobody can write to it again and there is no way back.
/// @param {Struct} tag
/// @param {String} confirm the macro NFC_CONFIRM_PERMANENT, after the player said yes to nfc_read_only_warning()
/// @param {Function} callback
/// @returns {Real} NFCError
function nfc_make_read_only(_tag, _confirm, _callback)
{
    __nfc_need_function(_callback, "nfc_make_read_only");
    if (!is_string(_confirm) || _confirm != NFC_CONFIRM_PERMANENT)
        return __nfc_refuse(NFCError.NotConfirmed, "Nothing was done. " + nfc_read_only_warning() + " Pass NFC_CONFIRM_PERMANENT to do it", is_struct(_tag) ? _tag : undefined, _callback);
    var _error = __nfc_begin(_tag, _callback, "nfc_make_read_only");
    if (_error != NFCError.Ok) return _error;
    if (!_tag.has_ndef) return __nfc_finish(NFCError.NotFormatted, "write a message first");
    if (!_tag.can_make_read_only) return __nfc_finish(NFCError.Unsupported, "this tag can't be made read-only here");
    var _done = method({ tag: _tag }, function(_r)
    {
        if (_r.error == NFCError.Ok) { tag.writable = false; tag.can_make_read_only = false; }
        __nfc_finish(_r.error, _r.message, _r.error == NFCError.Ok && tag.by_pages);
    });
    if (_tag.by_pages) __nfc_t2_lock(_tag, _done);
    else __nfc_request("lock", _tag, 0, 0, [], false, _done);
    return NFCError.Ok;
}

// ------------------------------------------------------------------------------------------------------------- pages

/// Reads pages of an NTAG or MIFARE Ultralight tag, 4 bytes each. result.bytes has them
/// @param {Struct} tag
/// @param {Real} first 0 to 230
/// @param {Real} count
/// @param {Function} callback
/// @returns {Real} NFCError
function nfc_pages_read(_tag, _first, _count, _callback)
{
    var _error = __nfc_begin(_tag, _callback, "nfc_pages_read");
    if (_error != NFCError.Ok) return _error;
    if (!_tag.has_pages) return __nfc_finish(NFCError.Unsupported, "this tag has no pages, or this platform can't read them");
    if (!is_numeric(_first) || !is_numeric(_count) || _first != floor(_first) || _count != floor(_count) || _first < 0 || _count < 1 || _first + _count > 231)
        return __nfc_finish(NFCError.InvalidArgument, "pages go from 0 to 230");
    __nfc_request("pages_read", _tag, _first, _count, [], false, function(_r) { __nfc_finish(_r.error, _r.message, false, _r.bytes); });
    return NFCError.Ok;
}

/// Writes pages of an NTAG or MIFARE Ultralight tag, and reads them back. Only the pages for data (tag.first_page to
/// tag.last_page): the id, the locks and the password pages are refused, because mistakes there are for ever. This
/// writes over the NDEF message.
/// @param {Struct} tag
/// @param {Real} first
/// @param {Array<Real>} bytes 4 for each page
/// @param {Function} callback
/// @returns {Real} NFCError
function nfc_pages_write(_tag, _first, _bytes, _callback)
{
    var _error = __nfc_begin(_tag, _callback, "nfc_pages_write");
    if (_error != NFCError.Ok) return _error;
    if (!_tag.has_pages) return __nfc_finish(NFCError.Unsupported, "this tag has no pages, or this platform can't write them");
    if (!is_numeric(_first) || _first != floor(_first) || !__nfc_is_bytes(_bytes) || array_length(_bytes) == 0 || array_length(_bytes) % 4 != 0)
        return __nfc_finish(NFCError.InvalidArgument, "give the first page and 4 bytes for each page");
    if (_first < _tag.first_page || _first + array_length(_bytes) div 4 - 1 > _tag.last_page)
        return __nfc_finish(NFCError.Refused, $"only pages {_tag.first_page} to {_tag.last_page} are for data");
    if (_tag.has_ndef && !_tag.writable) return __nfc_finish(NFCError.ReadOnly, "the tag is read-only");
    __nfc_request("pages_write", _tag, _first, 0, _bytes, false, method({ tag: _tag, page: _first, bytes: __nfc_copy(_bytes) }, function(_r)
    {
        if (_r.error != NFCError.Ok) { __nfc_finish(_r.error, _r.message, false, []); return; }
        __nfc_request("pages_read", tag, page, array_length(bytes) div 4, [], false, method(self, function(_c)
        {
            var _same = _c.error == NFCError.Ok && __nfc_same_bytes(_c.bytes, bytes);
            if (_c.error != NFCError.Ok) __nfc_finish(_c.error, "written, but reading back failed: " + _c.message, false, []);
            else __nfc_finish(_same ? NFCError.Ok : NFCError.VerifyFailed, _same ? "" : "the tag holds something else than was written", _same, _c.bytes);
        }));
    }));
    return NFCError.Ok;
}

// --------------------------------------------------------------------------------------------- started from a tag

/// @ignore
function __nfc_launch_tag(_e)
{
    var _tag = __nfc_new_tag(_e);
    _tag.present = false; // only what Android read: hold the tag there again to write
    _tag.simulated = false;
    __nfc_tag_content(_tag, _e.error, _e.message, __nfc_from_base64(_e.data));
    return _tag;
}

/// Android: on_tag(tag) is called when a tag started the game, or was held to the phone while the game was open but not
/// scanning. Needs the extension option "Start from tags of this type".
/// @param {Function} on_tag undefined: no more
function nfc_launch_listen(_on_tag)
{
    __nfc_need_function(_on_tag, "nfc_launch_listen");
    __nfc().on_launch = _on_tag;
    if (is_undefined(_on_tag) || os_browser != browser_not_a_browser || os_type != os_android) return;
    __nfc_listen();
    var _t = __nfc_sdk_launch();
    if (is_string(_t) && _t != "") __nfc_on_text(_t);
}

// ------------------------------------------------------------------------------------------------------------- names

/// @param {Real} error
/// @returns {String}
function nfc_error_name(_error)
{
    switch (_error)
    {
        case NFCError.Ok: return "Ok";
        case NFCError.Unsupported: return "Unsupported";
        case NFCError.NoReader: return "NoReader";
        case NFCError.Off: return "Off";
        case NFCError.NoPermission: return "NoPermission";
        case NFCError.NeedsPress: return "NeedsPress";
        case NFCError.Busy: return "Busy";
        case NFCError.NotScanning: return "NotScanning";
        case NFCError.TagLost: return "TagLost";
        case NFCError.NotFormatted: return "NotFormatted";
        case NFCError.TooBig: return "TooBig";
        case NFCError.ReadOnly: return "ReadOnly";
        case NFCError.Protected: return "Protected";
        case NFCError.Damaged: return "Damaged";
        case NFCError.InvalidArgument: return "InvalidArgument";
        case NFCError.NotConfirmed: return "NotConfirmed";
        case NFCError.Refused: return "Refused";
        case NFCError.Cancelled: return "Cancelled";
        case NFCError.Timeout: return "Timeout";
        case NFCError.VerifyFailed: return "VerifyFailed";
        case NFCError.IOError: return "IOError";
    }
    return "Unknown";
}

/// @param {Real} kind
/// @returns {String}
function nfc_kind_name(_kind)
{
    switch (_kind)
    {
        case NFCKind.Type1: return "Type 1 (Topaz)";
        case NFCKind.Type2: return "NTAG or MIFARE Ultralight";
        case NFCKind.Type3: return "Type 3 (FeliCa)";
        case NFCKind.Type4: return "Type 4";
        case NFCKind.Type5: return "Type 5 (ISO 15693)";
        case NFCKind.Classic: return "MIFARE Classic";
    }
    return "Unknown";
}
