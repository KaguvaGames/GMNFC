// GMNFC: the pretend reader. It plays tags in memory, page by page, so the same code runs as with a real USB reader, or, in
// the style "phone", the same requests as with a phone. For tests, and for work without a phone or a tag.
//   nfc_simulator_start();  var _t = nfc_simulator_tag("NTAG213", { records: [nfc_record_text("Hello")] });
//   nfc_scan_start(on_event);  nfc_simulator_tap(_t);  ...  nfc_simulator_take_away();

/// The pretend reader takes the place of the real one. Refuses while a scan runs.
/// @param {String} [style] "reader": page by page, like a USB reader. "phone": whole messages, like Android and iOS.
///   "browser": like Web NFC, which can't read back or tell that a tag is gone
/// @returns {Bool}
function nfc_simulator_start(_style = "reader")
{
    if (_style != "reader" && _style != "phone" && _style != "browser") throw "GMNFC: nfc_simulator_start: the style is \"reader\", \"phone\" or \"browser\"";
    var _s = __nfc();
    if (_s.scanning) return false;
    _s.sim = true;
    _s.simulator = { style: _style, tag: undefined, handle: 0, wait: 2, enabled: true, has_reader: true, runs: 0, events: [], shared: undefined };
    return true;
}

/// Back to the real reader
function nfc_simulator_stop()
{
    var _s = __nfc();
    if (!_s.sim) return;
    nfc_scan_stop();
    nfc_share_stop();
    _s.sim = false;
    _s.simulator = undefined;
}

/// @returns {Bool}
function nfc_simulator_is_running() { return __nfc().sim; }

/// Switches the pretend NFC off or on, or takes the reader away
/// @param {Bool} enabled
/// @param {Bool} [has_reader]
function nfc_simulator_set_enabled(_enabled, _has_reader = true)
{
    var _m = __nfc().simulator;
    if (is_undefined(_m)) return;
    _m.enabled = bool(_enabled);
    _m.has_reader = bool(_has_reader);
    if (!_m.enabled || !_m.has_reader) nfc_simulator_take_away();
    __nfc_sim_send({ what: "state", enabled: _m.enabled && _m.has_reader, message: !_m.has_reader ? "the reader was unplugged" : (_m.enabled ? "NFC is on" : "NFC is off") });
}

/// Makes a pretend tag. kind: "NTAG213", "NTAG215", "NTAG216", "ULTRALIGHT" or "OTHER" (an id and nothing else), or a card
/// that gets refused: "BANK CARD", "PASSPORT", "TRANSPORT CARD".
/// options: records or bytes: what is on it; blank: fresh from a factory that didn't prepare it; read_only; password: the
/// pages ask for one; damaged: true for a broken memory, or an array of bytes to put at page 4; uid: hexadecimal text;
/// break_after: the tag is gone after so many written pages (-1: never); wrong_write: it forgets one written page
/// @param {String} kind
/// @param {Struct} [options]
/// @returns {Struct}
function nfc_simulator_tag(_kind, _options = {})
{
    static _count = 0;
    _count += 1;
    _kind = string_upper(_kind);
    var _pages = 0;
    var _size = 0;
    var _refused = ""; // or the names of the chip's kinds, as Android gives them
    switch (_kind)
    {
        case "NTAG213": _pages = 45; _size = 0x12; break;
        case "NTAG215": _pages = 135; _size = 0x3E; break;
        case "NTAG216": _pages = 231; _size = 0x6D; break;
        case "ULTRALIGHT": _pages = 16; _size = 0x06; break;
        case "OTHER": break;
        case "BANK CARD": _refused = "IsoDep,NfcA"; break;
        case "PASSPORT": _refused = "IsoDep,NfcB"; break;
        case "TRANSPORT CARD": _refused = "MifareClassic,NfcA,NdefFormatable"; break;
        default: throw "GMNFC: nfc_simulator_tag: unknown kind " + _kind;
    }
    var _uid = nfc_hex_to_bytes(string(_options[$ "uid"] ?? ("04" + nfc_bytes_to_hex([(_count >> 8) & 255, _count & 255, 0x5A, 0x12, 0x34, 0x80]))));
    if (is_undefined(_uid)) throw "GMNFC: nfc_simulator_tag: the uid is no hexadecimal text";
    var _t = { kind: _kind, uid: nfc_bytes_to_hex(_uid), refused: _refused != "", techs: _refused, pages: _pages, size: _size, mem: array_create(_pages * 4, 0),
        password: bool(_options[$ "password"] ?? false),
        break_after: real(_options[$ "break_after"] ?? -1), wrong_write: bool(_options[$ "wrong_write"] ?? false), writes: 0 };
    if (_pages == 0) return _t;
    if (array_length(_uid) == 7)
    {
        __nfc_sim_put(_t, 0, [_uid[0], _uid[1], _uid[2], 0x88 ^ _uid[0] ^ _uid[1] ^ _uid[2], _uid[3], _uid[4], _uid[5], _uid[6], _uid[3] ^ _uid[4] ^ _uid[5] ^ _uid[6], 0x48]);
    }
    if (bool(_options[$ "blank"] ?? false)) return _t;
    __nfc_sim_put(_t, 12, [0xE1, 0x10, _size, 0]);
    var _start = 16;
    if (_kind == "NTAG213") { __nfc_sim_put(_t, 16, [1, 3, 0xA0, 0x0C, 0x34]); _start = 21; } // the maker puts this block there
    var _bytes = [];
    if (struct_exists(_options, "bytes")) _bytes = _options.bytes;
    else if (struct_exists(_options, "records")) _bytes = nfc_ndef_encode(_options.records);
    if (array_length(_bytes) > __nfc_t2_room(_size * 8, _start - 16)) throw $"GMNFC: nfc_simulator_tag: {array_length(_bytes)} bytes don't fit on {_kind}";
    __nfc_sim_put(_t, _start, __nfc_sim_block(_bytes, _size * 8 - (_start - 16)));
    var _damaged = _options[$ "damaged"] ?? false;
    if (is_array(_damaged)) __nfc_sim_put(_t, 16, _damaged);
    else if (_damaged) __nfc_sim_put(_t, 16, [3, 0xFF, 0xFF, 0x00]);
    if (bool(_options[$ "read_only"] ?? false)) __nfc_sim_lock(_t);
    return _t;
}

/// Holds a pretend tag to the reader
/// @param {Struct} sim_tag
/// @returns {Bool} false when no scan runs
function nfc_simulator_tap(_sim_tag)
{
    var _s = __nfc();
    var _m = _s.simulator;
    if (is_undefined(_m) || !_s.scanning || !_m.enabled || !_m.has_reader) return false;
    if (!is_undefined(_m.tag)) nfc_simulator_take_away();
    if (_sim_tag.refused) { __nfc_sim_send({ what: "refused", techs: _sim_tag.techs }); return true; }
    _m.handle += 1;
    _m.tag = _sim_tag;
    _sim_tag.writes = 0;
    var _e = { what: "tag", tag: _m.handle, uid: _sim_tag.uid, kind: (_sim_tag.pages > 0) ? NFCKind.Type2 : NFCKind.Type5, ndef: "none", capacity: 0,
        writable: false, can_lock: false, pages: _sim_tag.pages > 0 && _m.style == "reader", has_data: false, data: "", error: NFCError.Ok, message: "" };
    if (_m.style != "reader" && _sim_tag.pages > 0)
    {
        var _r = __nfc_sim_message(_sim_tag);
        _e.ndef = _r.state;
        _e.capacity = _r.capacity;
        _e.writable = _r.writable || _r.state == "blank";
        _e.can_lock = _r.state == "ndef" && _r.writable;
        _e.pages = _m.style == "phone" && _r.state != "blank";
        if (_m.style == "browser")
        {
            _e.ndef = "ndef"; // browsers don't say more
            _e.capacity = 0;
            _e.writable = true;
            _e.can_lock = true;
            _e.has_data = true;
            _e.data = __nfc_to_base64(_r.bytes);
            _e.error = _r.error;
            _e.message = _r.message;
        }
    }
    __nfc_sim_send(_e);
    return true;
}

/// Another pretend phone reads the message of nfc_share_start() (style "phone" only).
/// @returns {Struct|Undefined} what it read, as nfc_ndef_decode() gives it, or undefined when nothing is shown
function nfc_simulator_read_share()
{
    var _m = __nfc().simulator;
    if (is_undefined(_m) || is_undefined(_m.shared) || !_m.enabled) return undefined;
    __nfc_sim_send({ what: "shared" });
    return nfc_ndef_decode(_m.shared);
}

/// @ignore
function __nfc_sim_share(_bytes) { __nfc().simulator.shared = _bytes; }

/// Takes the pretend tag away
function nfc_simulator_take_away()
{
    var _m = __nfc().simulator;
    if (is_undefined(_m) || is_undefined(_m.tag)) return;
    _m.tag = undefined;
    if (_m.style != "browser") __nfc_sim_send({ what: "lost", tag: _m.handle });
}

/// The message on a pretend tag: { state, error, message, bytes, records, writable }
/// @param {Struct} sim_tag
/// @returns {Struct}
function nfc_simulator_look(_sim_tag)
{
    var _r = __nfc_sim_message(_sim_tag);
    if (_r.error == NFCError.Ok) _r.records = __nfc_decode(_r.bytes, 0).records;
    return _r;
}

// ------------------------------------------------------------------------------------------------------------- inside

/// @ignore
function __nfc_sim_put(_t, _at, _bytes)
{
    var _m = _t.mem;
    for (var _i = 0; _i < array_length(_bytes); _i++) if (_at + _i < array_length(_m)) _m[@ _at + _i] = _bytes[_i];
}
/// @ignore
function __nfc_sim_block(_bytes, _room)
{
    var _n = array_length(_bytes);
    var _block = (_n < 255) ? [3, _n] : [3, 255, _n >> 8, _n & 255];
    __nfc_append(_block, _bytes);
    if (array_length(_block) < _room) array_push(_block, 0xFE);
    return _block;
}
/// @ignore
function __nfc_sim_lock(_t)
{
    __nfc_sim_put(_t, 15, [0x0F]);
    __nfc_sim_put(_t, 10, [0xFF, 0xFF]);
    var _l = __nfc_t2_locks(_t.size);
    if (_l.page >= 0) __nfc_sim_put(_t, _l.page * 4, _l.bytes);
}

/// What a phone would find on the tag
/// @ignore
function __nfc_sim_message(_t)
{
    var _r = { state: "none", error: NFCError.Ok, message: "", bytes: [], capacity: 0, writable: false, at: 0, area: 0, records: [] };
    if (_t.pages == 0) return _r;
    var _h = __nfc_t2_header([_t.mem[12], _t.mem[13], _t.mem[14], _t.mem[15]]);
    _r.state = _h.state;
    _r.area = _h.area;
    if (_h.state != "ndef") return _r;
    _r.writable = _h.writable;
    if (_t.password) { _r.error = NFCError.Protected; _r.message = "the tag asks for a password"; return _r; }
    var _mem = array_create(_h.area, 0);
    for (var _i = 0; _i < _h.area; _i++) _mem[_i] = _t.mem[16 + _i];
    var _f = __nfc_t2_find(_mem, _h.area);
    if (_f.state == "damaged") { _r.error = NFCError.Damaged; _r.message = "the tag's memory makes no sense"; _r.capacity = __nfc_t2_room(_h.area, 0); return _r; }
    _r.at = max(0, _f.at);
    _r.capacity = __nfc_t2_room(_h.area, _r.at);
    if (_f.state == "found") for (var _i = 0; _i < _f.length; _i++) array_push(_r.bytes, _mem[_f.at + _f.head + _i]);
    return _r;
}

/// @ignore
function __nfc_sim_info()
{
    var _m = __nfc().simulator;
    var _full = _m.style != "browser";
    return json_stringify({ supported: true, has_reader: _m.has_reader, enabled: _m.enabled && _m.has_reader, backend: "pretend " + _m.style, shows_sheet: false,
        needs_press: false, tells_lost: _full, can_use_pages: _full, can_make_read_only: true, can_verify: _full, can_share: _m.style == "phone",
        readers: (_m.has_reader && _m.style == "reader") ? ["Pretend reader"] : [], message: _m.has_reader ? (_m.enabled ? "" : "NFC is off") : "no reader" });
}
/// @ignore
function __nfc_sim_start() { var _m = __nfc().simulator; _m.runs += 1; _m.tag = undefined; }
/// @ignore
function __nfc_sim_stop() { var _m = __nfc().simulator; _m.runs += 1; _m.tag = undefined; }

/// Events arrive some frames later and in order, as from a real reader
/// @ignore
function __nfc_sim_send(_e)
{
    var _m = __nfc().simulator;
    array_push(_m.events, { e: _e, run: _m.runs });
    call_later(_m.wait, time_source_units_frames, method({ m: _m }, function()
    {
        var _next = m.events[0];
        array_delete(m.events, 0, 1);
        if (__nfc().simulator == m && m.runs == _next.run) __nfc_on_event(_next.e);
    }));
}
/// @ignore
function __nfc_sim_answer(_id, _error, _message = "", _bytes = [])
{
    __nfc_sim_send({ what: "answer", number: _id, error: _error, message: _message, data: __nfc_to_base64(_bytes) });
}

/// Is a page closed by its lock bits?
/// @ignore
function __nfc_sim_locked(_t, _page)
{
    if (_page == 2) return false;
    if (_page < 8) return ((_t.mem[10] >> _page) & 1) != 0;
    if (_page < 16) return ((_t.mem[11] >> (_page - 8)) & 1) != 0;
    if (_t.pages <= 16) return false;
    var _l = __nfc_t2_locks(_t.size);
    if (_page >= _l.page) return false;
    var _bit = (_page - 16) div ((_t.size == 0x12) ? 2 : 16);
    return ((_t.mem[_l.page * 4 + (_bit div 8)] >> (_bit % 8)) & 1) != 0;
}

/// Writes one page as the chip does. Returns an error
/// @ignore
function __nfc_sim_write_page(_t, _page, _bytes, _from)
{
    if (_page < 2 || _page >= _t.pages || __nfc_sim_locked(_t, _page) || (_t.password && _page >= 4)) return NFCError.Protected;
    var _locks = (_t.pages > 16) ? __nfc_t2_locks(_t.size).page : -1;
    var _only_on = _page == 2 || _page == 3 || _page == _locks; // these bits can go on and never off again
    var _m = _t.mem;
    for (var _i = 0; _i < 4; _i++)
    {
        if (_page == 2 && _i < 2) continue;
        var _old = _m[_page * 4 + _i];
        var _new = _bytes[_from + _i];
        _m[@ _page * 4 + _i] = _only_on ? (_old | _new) : _new;
    }
    return NFCError.Ok;
}

/// The tag goes away in the middle of the work
/// @ignore
function __nfc_sim_break(_id, _t)
{
    _t.break_after = -1;
    __nfc_sim_answer(_id, NFCError.TagLost, "the tag was taken away");
    nfc_simulator_take_away();
}

/// @ignore
function __nfc_sim_request(_id, _op, _handle, _first, _count, _data, _format)
{
    var _m = __nfc().simulator;
    var _t = _m.tag;
    if (is_undefined(_t) || _m.handle != _handle) { __nfc_sim_answer(_id, NFCError.TagLost, "the tag was taken away"); return; }
    var _bytes = __nfc_from_base64(_data);
    if (_op == "pages_read")
    {
        if (_t.password && _first + _count > 4) { __nfc_sim_answer(_id, NFCError.Protected, "the tag asks for a password"); return; }
        if (_first + _count > _t.pages) { __nfc_sim_answer(_id, NFCError.Protected, "the tag has no such page"); return; }
        var _out = array_create(_count * 4, 0);
        for (var _i = 0; _i < _count * 4; _i++) _out[_i] = _t.mem[_first * 4 + _i];
        __nfc_sim_answer(_id, NFCError.Ok, "", _out);
        return;
    }
    if (_op == "pages_write")
    {
        for (var _p = 0; _p < array_length(_bytes) div 4; _p++)
        {
            if (_t.break_after >= 0 && _t.writes >= _t.break_after) { __nfc_sim_break(_id, _t); return; }
            _t.writes += 1;
            if (_t.wrong_write && _first + _p >= 6) { _t.wrong_write = false; continue; }
            var _e = __nfc_sim_write_page(_t, _first + _p, _bytes, _p * 4);
            if (_e != NFCError.Ok) { __nfc_sim_answer(_id, _e, $"the tag refused page {_first + _p}"); return; }
        }
        __nfc_sim_answer(_id, NFCError.Ok);
        return;
    }
    // whole messages, as phones and browsers do it
    var _r = __nfc_sim_message(_t);
    if (_op == "read") { __nfc_sim_answer(_id, _r.error, _r.message, _r.bytes); return; }
    if (_r.state != "ndef" && !(_op == "write" && _format && _r.state == "blank")) { __nfc_sim_answer(_id, NFCError.NotFormatted, "the tag can't hold NDEF"); return; }
    if (_r.error == NFCError.Protected) { __nfc_sim_answer(_id, _r.error, _r.message); return; }
    if (_r.state == "ndef" && !_r.writable) { __nfc_sim_answer(_id, NFCError.ReadOnly, "the tag is read-only"); return; }
    if (_op == "lock") { __nfc_sim_lock(_t); __nfc_sim_answer(_id, NFCError.Ok); return; }
    if (_r.state == "blank") __nfc_sim_put(_t, 12, [0xE1, 0x10, _t.size, 0]);
    var _area = _t.size * 8;
    if (array_length(_bytes) > __nfc_t2_room(_area, _r.at)) { __nfc_sim_answer(_id, NFCError.TooBig, "the message doesn't fit"); return; }
    if (_t.break_after >= 0) { __nfc_sim_break(_id, _t); return; }
    if (_t.wrong_write) { _t.wrong_write = false; _bytes[array_length(_bytes) - 1] = _bytes[array_length(_bytes) - 1] ^ 1; }
    __nfc_sim_put(_t, 16 + _r.at, __nfc_sim_block(_bytes, _area - _r.at));
    __nfc_sim_answer(_id, NFCError.Ok);
}
