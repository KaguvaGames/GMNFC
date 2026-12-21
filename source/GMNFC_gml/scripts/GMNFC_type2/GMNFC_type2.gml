// GMNFC: NFC Forum Type 2 tags (NTAG213/215/216 and MIFARE Ultralight), read and written page by page. A page has 4 bytes.
// Phones do this work themselves for tags that already hold NDEF. USB readers, blank tags and the pretend reader use this.
//   page 0-1  the id            page 2  bytes 2-3: lock bits       page 3  what the tag holds: E1, version, size / 8, access
//   page 4..  blocks of [kind, length, data]: 3 = the NDEF message, 0xFE = the end
// Every function works in steps through __nfc_request() and ends with one call of _done(result).

/// Looks for the NDEF block in the bytes from page 4 on (_mem may stop early).
/// Returns { state, need, at, head, length }: state "found", "more" (read up to _need bytes), "none" (room at _at), "damaged"
/// @ignore
function __nfc_t2_find(_mem, _area)
{
    var _have = min(array_length(_mem), _area);
    var _at = 0;
    for (var _guard = 0; _guard <= _area; _guard++)
    {
        if (_at >= _area) return { state: "none", at: -1, head: 0, length: 0, need: 0 };
        if (_at >= _have) return { state: "more", at: _at, head: 0, length: 0, need: min(_area, _at + 16) };
        var _t = _mem[_at];
        if (_t == 0) { _at += 1; continue; }
        if (_t == 0xFE) return { state: "none", at: _at, head: 0, length: 0, need: 0 };
        if (_at + 1 >= _area) return { state: "damaged", at: _at, head: 0, length: 0, need: 0 };
        if (_at + 1 >= _have) return { state: "more", at: _at, head: 0, length: 0, need: min(_area, _at + 16) };
        var _length = _mem[_at + 1];
        var _head = 2;
        if (_length == 0xFF)
        {
            if (_at + 3 >= _area) return { state: "damaged", at: _at, head: 0, length: 0, need: 0 };
            if (_at + 3 >= _have) return { state: "more", at: _at, head: 0, length: 0, need: min(_area, _at + 16) };
            _length = _mem[_at + 2] * 256 + _mem[_at + 3];
            _head = 4;
        }
        if (_at + _head + _length > _area) return { state: "damaged", at: _at, head: _head, length: _length, need: 0 };
        if (_t == 3)
        {
            var _all = _at + _head + _length;
            return { state: (_have >= _all) ? "found" : "more", at: _at, head: _head, length: _length, need: _all };
        }
        _at += _head + _length;
    }
    return { state: "damaged", at: _at, head: 0, length: 0, need: 0 };
}

/// The longest message that fits behind place _at
/// @ignore
function __nfc_t2_room(_area, _at)
{
    var _free = _area - _at;
    if (_free < 2) return 0;
    return (_free - 2 <= 254) ? _free - 2 : max(254, _free - 4);
}

/// What page 3 says: { state: "ndef"|"blank"|"none", area, writable, readable }
/// @ignore
function __nfc_t2_header(_cc)
{
    if (_cc[0] == 0 && _cc[1] == 0 && _cc[2] == 0 && _cc[3] == 0) return { state: "blank", area: 48, writable: true, readable: true };
    if (_cc[0] != 0xE1 || (_cc[1] >> 4) != 1 || _cc[2] == 0) return { state: "none", area: 0, writable: false, readable: false };
    return { state: "ndef", area: _cc[2] * 8, writable: (_cc[3] & 15) == 0, readable: (_cc[3] >> 4) == 0 };
}

/// Reads the tag. _done({ error, message, state, area, writable, capacity, at, bytes, mem, cc })
/// @ignore
function __nfc_t2_read(_tag, _done)
{
    var _job = { tag: _tag, done: _done, mem: [], cc: [0, 0, 0, 0], area: 0, writable: false, rounds: 0 };
    _job.finish = method(_job, function(_error, _message, _state, _at = 0, _bytes = [])
    {
        done({ error: _error, message: _message, state: _state, area: area, writable: writable, at: _at,
            capacity: (_state == "ndef") ? __nfc_t2_room(area, _at) : ((_state == "blank") ? 46 : 0), bytes: _bytes, mem: mem, cc: cc });
    });
    _job.look = method(_job, function()
    {
        var _f = __nfc_t2_find(mem, area);
        if (_f.state == "damaged") { finish(NFCError.Damaged, "the tag's memory makes no sense: write it again to repair it", "ndef", 0); return; }
        if (_f.state == "none")
        {
            if (_f.at < 0) finish(NFCError.Damaged, "the tag has no room for a message", "ndef", area);
            else finish(NFCError.Ok, "", "ndef", _f.at);
            return;
        }
        if (_f.state == "found")
        {
            var _bytes = array_create(_f.length, 0);
            for (var _i = 0; _i < _f.length; _i++) _bytes[_i] = mem[_f.at + _f.head + _i];
            finish(NFCError.Ok, "", "ndef", _f.at, _bytes);
            return;
        }
        rounds += 1;
        if (rounds > 64) { finish(NFCError.Damaged, "the tag's memory makes no sense", "ndef", 0); return; }
        var _have = array_length(mem) div 4;
        var _want = ceil(min(_f.need, area) / 4);
        __nfc_request("pages_read", tag, 4 + _have, max(1, _want - _have), [], false, more);
    });
    _job.more = method(_job, function(_r)
    {
        if (_r.error != NFCError.Ok) { finish(_r.error, _r.message, "ndef", 0); return; }
        __nfc_append(mem, _r.bytes);
        look();
    });
    _job.first = method(_job, function(_r)
    {
        if (_r.error == NFCError.Protected && rounds == 0) // a password usually starts at page 4: the first pages still tell what it is
        {
            rounds = 1;
            __nfc_request("pages_read", tag, 0, 4, [], false, first);
            return;
        }
        if (_r.error != NFCError.Ok) { finish(_r.error, _r.message, "none"); return; }
        if (array_length(_r.bytes) < 16) { finish(NFCError.IOError, "the reader sent too few bytes", "none"); return; }
        for (var _i = 0; _i < 4; _i++) cc[_i] = _r.bytes[12 + _i];
        var _h = __nfc_t2_header(cc);
        area = _h.area;
        writable = _h.writable;
        if (_h.state != "ndef") { finish(NFCError.Ok, "", _h.state); return; }
        if (!_h.readable) { finish(NFCError.Protected, "the tag does not let anyone read it", "ndef", 0); return; }
        for (var _i = 16; _i < array_length(_r.bytes); _i++) array_push(mem, _r.bytes[_i]);
        look();
    });
    __nfc_request("pages_read", _tag, 0, 8, [], false, _job.first);
}

/// Writes a message. The length goes in last: a tag that is taken away half-way looks empty instead of broken.
/// _done({ error, message })
/// @ignore
function __nfc_t2_write(_tag, _bytes, _format, _done)
{
    var _job = { tag: _tag, bytes: _bytes, format: _format, done: _done, pages: [], start: 0, head_page: 0, stage: 0 };
    _job.finish = method(_job, function(_error, _message) { done({ error: _error, message: _message }); });

    _job.put = method(_job, function(_area, _at, _mem)
    {
        var _n = array_length(bytes);
        if (_n > __nfc_t2_room(_area, _at)) { finish(NFCError.TooBig, $"the message has {_n} bytes, this tag holds {__nfc_t2_room(_area, _at)}"); return; }
        var _image = [];
        for (var _i = 0; _i < _at; _i++) array_push(_image, _mem[_i]); // blocks that other chips put before the message stay
        array_push(_image, 3);
        if (_n < 255) array_push(_image, _n);
        else array_push(_image, 255, _n >> 8, _n & 255);
        __nfc_append(_image, bytes);
        if (array_length(_image) < _area) array_push(_image, 0xFE);
        while (array_length(_image) % 4 != 0) array_push(_image, 0);
        // the page that holds the length is written first with 0 and at the end with the real length
        head_page = (_at + 1) div 4;
        start = _at div 4;
        pages = _image;
        var _first = [];
        for (var _i = start * 4; _i < head_page * 4 + 4; _i++) array_push(_first, (_i == _at + 1) ? 0 : _image[_i]);
        stage = 1;
        __nfc_request("pages_write", tag, 4 + start, 0, _first, false, next);
    });
    _job.next = method(_job, function(_r)
    {
        if (_r.error != NFCError.Ok) { finish(_r.error, _r.message); return; }
        stage += 1;
        if (stage == 2)
        {
            var _rest = [];
            for (var _i = head_page * 4 + 4; _i < array_length(pages); _i++) array_push(_rest, pages[_i]);
            if (array_length(_rest) > 0) { __nfc_request("pages_write", tag, 4 + head_page + 1, 0, _rest, false, next); return; }
            stage = 3;
        }
        if (stage == 3)
        {
            var _last = [];
            for (var _i = head_page * 4; _i < head_page * 4 + 4; _i++) array_push(_last, pages[_i]);
            __nfc_request("pages_write", tag, 4 + head_page, 0, _last, false, next);
            return;
        }
        finish(NFCError.Ok, "");
    });

    __nfc_t2_read(_tag, method(_job, function(_r)
    {
        if (_r.state == "blank")
        {
            if (!format) { finish(NFCError.NotFormatted, "the tag is blank: write with { format: true } to prepare it"); return; }
            // 48 bytes is right for every chip of the family. Page 3 can only be set once: this stays for ever
            __nfc_request("pages_write", tag, 3, 0, [0xE1, 0x10, 6, 0], false, method(self, function(_w)
            {
                if (_w.error != NFCError.Ok) { finish(_w.error, _w.message); return; }
                put(48, 0, []);
            }));
            return;
        }
        if (_r.error != NFCError.Ok && _r.error != NFCError.Damaged) { finish(_r.error, _r.message); return; }
        if (_r.state != "ndef") { finish(NFCError.NotFormatted, "this tag can't hold NDEF messages"); return; }
        if (!_r.writable) { finish(NFCError.ReadOnly, "the tag is read-only"); return; }
        if (_r.error == NFCError.Damaged) put(_r.area, 0, []); // start over
        else put(_r.area, _r.at, _r.mem);
    }));
}

/// The lock bits of the pages from 16 on, by the size in page 3: { page, bytes }, or undefined for chips this script doesn't know
/// @ignore
function __nfc_t2_locks(_size)
{
    switch (_size)
    {
        case 0x06: return { page: -1, bytes: [] };                    // Ultralight: pages 3-15 only
        case 0x12: return { page: 40, bytes: [0xFF, 0x0F, 0x3F, 0] };  // NTAG213
        case 0x3E: return { page: 130, bytes: [0xFF, 0, 0x0F, 0] };    // NTAG215
        case 0x6D: return { page: 226, bytes: [0xFF, 0x3F, 0x7F, 0] }; // NTAG216
    }
    return undefined;
}

/// Makes the tag read-only for ever. _done({ error, message })
/// @ignore
function __nfc_t2_lock(_tag, _done)
{
    var _job = { tag: _tag, done: _done, steps: [], at: 0 };
    _job.finish = method(_job, function(_error, _message) { done({ error: _error, message: _message }); });
    _job.next = method(_job, function(_r)
    {
        if (_r.error != NFCError.Ok)
        {
            finish(_r.error, _r.message + ((at > 1) ? ". Part of the tag is locked already: hold it on the reader and try again to finish" : ""));
            return;
        }
        if (at >= array_length(steps))
        {
            __nfc_request("pages_read", tag, 2, 2, [], false, method(self, function(_c)
            {
                if (_c.error != NFCError.Ok) { finish(_c.error, _c.message); return; }
                var _good = _c.bytes[2] == 0xFF && _c.bytes[3] == 0xFF && (_c.bytes[7] & 15) == 15;
                finish(_good ? NFCError.Ok : NFCError.VerifyFailed, _good ? "" : "the tag did not take every lock");
            }));
            return;
        }
        var _s = steps[at];
        at += 1;
        __nfc_request("pages_write", tag, _s.page, 0, _s.bytes, false, next);
    });
    __nfc_request("pages_read", _tag, 2, 2, [], false, method(_job, function(_r)
    {
        if (_r.error != NFCError.Ok) { finish(_r.error, _r.message); return; }
        var _cc = [_r.bytes[4], _r.bytes[5], _r.bytes[6], _r.bytes[7]];
        var _locks = __nfc_t2_locks(_cc[2]);
        if (__nfc_t2_header(_cc).state != "ndef") { finish(NFCError.NotFormatted, "write a message first"); return; }
        if (is_undefined(_locks)) { finish(NFCError.Unsupported, "this chip is not one that the extension knows how to lock"); return; }
        // the far pages first, then page 3, then the lock that also closes page 3
        if (_locks.page >= 0) array_push(steps, { page: _locks.page, bytes: _locks.bytes });
        array_push(steps, { page: 3, bytes: [_cc[0], _cc[1], _cc[2], _cc[3] | 15] });
        array_push(steps, { page: 2, bytes: [_r.bytes[0], _r.bytes[1], 0xFF, 0xFF] });
        next({ error: NFCError.Ok, message: "", bytes: [] });
    }));
}
