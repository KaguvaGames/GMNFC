// GMNFC: NDEF records, the format that NFC tags use for text, web links and data. Plain GML, the same on every platform.
// A message is an array of records. nfc_record_*() makes records, nfc_ndef_encode() turns them into bytes and
// nfc_ndef_decode() reads bytes. Bytes are always arrays of numbers from 0 to 255.

#macro NFC_NDEF_MAX_BYTES 32768
#macro NFC_NDEF_MAX_RECORDS 256

/// The beginnings of links that NDEF stores as one number (NFC Forum, URI record)
/// @ignore
function __nfc_uri_starts()
{
    static _list = ["", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:", "ftp://anonymous:anonymous@", "ftp://ftp.",
        "ftps://", "sftp://", "smb://", "nfs://", "ftp://", "dav://", "news:", "telnet://", "imap:", "rtsp://", "urn:", "pop:", "sip:", "sips:",
        "tftp:", "btspp://", "btl2cap://", "btgoep://", "tcpobex://", "irdaobex://", "file://", "urn:epc:id:", "urn:epc:tag:", "urn:epc:pat:",
        "urn:epc:raw:", "urn:epc:", "urn:nfc:"];
    return _list;
}

// ------------------------------------------------------------------------------------------------------ text and bytes

/// Text as UTF-8 bytes
/// @param {String} text
/// @returns {Array<Real>}
function nfc_text_to_bytes(_text)
{
    _text = string(_text);
    var _out = [];
    var _n = string_length(_text);
    if (os_browser == browser_not_a_browser)
    {
        var _size = string_byte_length(_text);
        if (_size == 0) return _out;
        var _b = buffer_create(_size + 1, buffer_fixed, 1);
        buffer_write(_b, buffer_text, _text);
        _out = array_create(_size, 0);
        for (var _i = 0; _i < _size; _i++) _out[_i] = buffer_peek(_b, _i, buffer_u8);
        buffer_delete(_b);
        return _out;
    }
    // browsers: GameMaker writes letters such as emoji in a form that is not UTF-8, so this makes the bytes itself
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_ord_at(_text, _i);
        if (_c >= 0xD800 && _c <= 0xDBFF && _i < _n)
        {
            var _low = string_ord_at(_text, _i + 1);
            if (_low >= 0xDC00 && _low <= 0xDFFF) { _c = 0x10000 + (_c - 0xD800) * 1024 + (_low - 0xDC00); _i += 1; }
        }
        __nfc_put_utf8(_out, _c);
    }
    return _out;
}

/// @ignore
function __nfc_put_utf8(_out, _c)
{
    if (_c < 0x80) array_push(_out, _c);
    else if (_c < 0x800) array_push(_out, 0xC0 | (_c >> 6), 0x80 | (_c & 63));
    else if (_c < 0x10000) array_push(_out, 0xE0 | (_c >> 12), 0x80 | ((_c >> 6) & 63), 0x80 | (_c & 63));
    else array_push(_out, 0xF0 | (_c >> 18), 0x80 | ((_c >> 12) & 63), 0x80 | ((_c >> 6) & 63), 0x80 | (_c & 63));
}

/// Length of the UTF-8 letter at a place, 0 when the bytes there are no letter
/// @ignore
function __nfc_utf8_length(_bytes, _at, _end)
{
    var _a = _bytes[_at];
    if (_a > 0 && _a < 0x80) return 1;
    var _n = 0;
    if (_a >= 0xC2 && _a <= 0xDF) _n = 2;
    else if (_a >= 0xE0 && _a <= 0xEF) _n = 3;
    else if (_a >= 0xF0 && _a <= 0xF4) _n = 4;
    if (_n == 0 || _at + _n > _end) return 0;
    for (var _i = 1; _i < _n; _i++) if ((_bytes[_at + _i] & 0xC0) != 0x80) return 0;
    var _b = _bytes[_at + 1];
    if (_a == 0xE0 && _b < 0xA0) return 0;  // too long a form
    if (_a == 0xED && _b > 0x9F) return 0;  // half a UTF-16 pair
    if (_a == 0xF0 && _b < 0x90) return 0;
    if (_a == 0xF4 && _b > 0x8F) return 0;
    return _n;
}

/// UTF-8 bytes as text. Bytes that are no text become "?"
/// @param {Array<Real>} bytes
/// @param {Real} [from]
/// @param {Real} [count] -1: up to the end
/// @returns {String}
function nfc_bytes_to_text(_bytes, _from = 0, _count = -1)
{
    var _end = (_count < 0) ? array_length(_bytes) : min(array_length(_bytes), _from + _count);
    if (_end <= _from) return "";
    var _b = buffer_create(_end - _from + 1, buffer_fixed, 1);
    var _i = _from;
    while (_i < _end)
    {
        var _n = __nfc_utf8_length(_bytes, _i, _end);
        if (_n == 0) { buffer_write(_b, buffer_u8, 63); _i += 1; continue; }
        repeat (_n) { buffer_write(_b, buffer_u8, _bytes[_i]); _i += 1; }
    }
    buffer_write(_b, buffer_u8, 0);
    buffer_seek(_b, buffer_seek_start, 0);
    var _text = buffer_read(_b, buffer_string);
    buffer_delete(_b);
    return _text;
}

/// UTF-16 bytes (some tags use it for text) as text
/// @ignore
function __nfc_utf16_to_text(_bytes, _from)
{
    var _end = array_length(_bytes);
    var _big = true;
    if (_end - _from >= 2)
    {
        if (_bytes[_from] == 0xFE && _bytes[_from + 1] == 0xFF) _from += 2;
        else if (_bytes[_from] == 0xFF && _bytes[_from + 1] == 0xFE) { _from += 2; _big = false; }
    }
    var _out = [];
    var _high = 0;
    for (var _i = _from; _i + 1 < _end; _i += 2)
    {
        var _c = _big ? (_bytes[_i] * 256 + _bytes[_i + 1]) : (_bytes[_i + 1] * 256 + _bytes[_i]);
        if (_c >= 0xD800 && _c <= 0xDBFF) { if (_high != 0) array_push(_out, 63); _high = _c; continue; }
        if (_c >= 0xDC00 && _c <= 0xDFFF)
        {
            if (_high == 0) array_push(_out, 63);
            else __nfc_put_utf8(_out, 0x10000 + (_high - 0xD800) * 1024 + (_c - 0xDC00));
            _high = 0;
            continue;
        }
        if (_high != 0) { array_push(_out, 63); _high = 0; }
        __nfc_put_utf8(_out, _c);
    }
    if (_high != 0) array_push(_out, 63);
    return nfc_bytes_to_text(_out);
}

/// Bytes as hexadecimal text, "04a1ff"
/// @param {Array<Real>} bytes
/// @param {String} [between]
/// @returns {String}
function nfc_bytes_to_hex(_bytes, _between = "")
{
    static _digits = "0123456789abcdef";
    var _s = "";
    for (var _i = 0; _i < array_length(_bytes); _i++)
    {
        if (_i > 0) _s += _between;
        _s += string_char_at(_digits, (_bytes[_i] >> 4) + 1) + string_char_at(_digits, (_bytes[_i] & 15) + 1);
    }
    return _s;
}

/// Hexadecimal text as bytes; spaces, ":" and "-" are skipped. undefined when it is no hexadecimal text
/// @param {String} text
/// @returns {Array<Real>|Undefined}
function nfc_hex_to_bytes(_text)
{
    _text = string_lower(string_replace_all(string_replace_all(string_replace_all(_text, " ", ""), ":", ""), "-", ""));
    var _n = string_length(_text);
    if (_n % 2 != 0) return undefined;
    var _out = [];
    for (var _i = 1; _i <= _n; _i += 2)
    {
        var _a = string_pos(string_char_at(_text, _i), "0123456789abcdef") - 1;
        var _b = string_pos(string_char_at(_text, _i + 1), "0123456789abcdef") - 1;
        if (_a < 0 || _b < 0) return undefined;
        array_push(_out, _a * 16 + _b);
    }
    return _out;
}

/// @ignore
function __nfc_to_base64(_bytes)
{
    var _n = array_length(_bytes);
    if (_n == 0) return "";
    var _b = buffer_create(_n, buffer_fixed, 1);
    for (var _i = 0; _i < _n; _i++) buffer_poke(_b, _i, buffer_u8, _bytes[_i]);
    var _s = buffer_base64_encode(_b, 0, _n);
    buffer_delete(_b);
    return _s;
}

/// Without buffer_base64_decode(): on HTML5 that gives nothing for a text of 4 letters (1 to 3 bytes)
/// @ignore
function __nfc_from_base64(_text)
{
    var _out = [];
    if (!is_string(_text)) return _out;
    var _n = string_length(_text);
    var _value = 0;
    var _have = 0; // letters in _value
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_ord_at(_text, _i);
        var _v = -1;
        if (_c >= 65 && _c <= 90) _v = _c - 65;
        else if (_c >= 97 && _c <= 122) _v = _c - 71;
        else if (_c >= 48 && _c <= 57) _v = _c + 4;
        else if (_c == 43) _v = 62;
        else if (_c == 47) _v = 63;
        if (_v < 0) continue; // "=" at the end, line ends
        _value = _value * 64 + _v;
        _have += 1;
        if (_have < 4) continue;
        array_push(_out, _value div 65536, (_value div 256) mod 256, _value mod 256);
        _value = 0;
        _have = 0;
    }
    if (_have == 3) array_push(_out, _value div 1024, (_value div 4) mod 256);
    else if (_have == 2) array_push(_out, _value div 16);
    return _out;
}

/// True for an array of whole numbers from 0 to 255
/// @ignore
function __nfc_is_bytes(_bytes)
{
    if (!is_array(_bytes)) return false;
    for (var _i = 0; _i < array_length(_bytes); _i++)
    {
        var _v = _bytes[_i];
        if (!is_numeric(_v) || _v < 0 || _v > 255 || _v != floor(_v)) return false;
    }
    return true;
}

/// Text, a struct or array (stored as JSON), or bytes in { bytes: [...] }
/// @ignore
function __nfc_data_bytes(_data)
{
    if (is_string(_data)) return nfc_text_to_bytes(_data);
    if (is_struct(_data) && struct_exists(_data, "bytes") && struct_names_count(_data) == 1)
    {
        if (!__nfc_is_bytes(_data.bytes)) throw "GMNFC: bytes must be an array of whole numbers from 0 to 255";
        return __nfc_copy(_data.bytes);
    }
    if (is_struct(_data) || is_array(_data)) return __nfc_short_json(nfc_text_to_bytes(json_stringify(_data)));
    if (is_numeric(_data)) return nfc_text_to_bytes(string(_data));
    throw "GMNFC: data must be text, a struct, an array or { bytes: [...] }";
}

/// GameMaker writes the number 4 as 4.0 on most platforms: on a tag every byte counts, so ".0" goes away outside of texts
/// @ignore
function __nfc_short_json(_b)
{
    var _out = [];
    var _n = array_length(_b);
    var _in_text = false;
    for (var _i = 0; _i < _n; _i++)
    {
        var _c = _b[_i];
        if (_in_text)
        {
            if (_c == 92 && _i + 1 < _n) { array_push(_out, _c); _i += 1; _c = _b[_i]; } // backslash: the next letter is no end
            else if (_c == 34) _in_text = false;
        }
        else if (_c == 34) _in_text = true;
        else if (_c == 46 && _i + 1 < _n && _b[_i + 1] == 48)
        {
            var _next = (_i + 2 < _n) ? _b[_i + 2] : 0;
            if (_next == 44 || _next == 93 || _next == 125 || _next == 0) { _i += 1; continue; }
        }
        array_push(_out, _c);
    }
    return _out;
}

/// @ignore
function __nfc_copy(_a)
{
    var _n = array_length(_a);
    var _out = array_create(_n, 0);
    for (var _i = 0; _i < _n; _i++) _out[_i] = _a[_i];
    return _out;
}

/// @ignore
function __nfc_append(_to, _from)
{
    for (var _i = 0; _i < array_length(_from); _i++) array_push(_to, _from[_i]);
}

/// Letters that may be in a record's type: printable ASCII
/// @ignore
function __nfc_is_plain(_text, _max)
{
    if (!is_string(_text)) return false;
    var _n = string_length(_text);
    if (_n < 1 || _n > _max) return false;
    for (var _i = 1; _i <= _n; _i++)
    {
        var _c = string_ord_at(_text, _i);
        if (_c < 33 || _c > 126) return false;
    }
    return true;
}

// ------------------------------------------------------------------------------------------------------ making records

/// @ignore
function __nfc_record(_kind, _tnf, _type_name, _payload)
{
    return { kind: _kind, tnf: _tnf, type_name: _type_name, record_id: "", payload: _payload,
        text: "", lang: "", uri: "", title: "", records: [] };
}

/// A text for people, with its language
/// @param {String} text
/// @param {String} [lang] such as "en" or "es-MX"
/// @returns {Struct}
function nfc_record_text(_text, _lang = "en")
{
    if (!__nfc_is_plain(_lang, 63)) throw "GMNFC: nfc_record_text: the language must be a short code such as \"en\"";
    var _p = nfc_text_to_bytes(_lang);
    array_insert(_p, 0, array_length(_p));
    __nfc_append(_p, nfc_text_to_bytes(_text));
    return __nfc_fill(__nfc_record("text", 1, "T", _p));
}

/// A link: a web page, tel:, mailto: or your own scheme
/// @param {String} uri
/// @returns {Struct}
function nfc_record_uri(_uri)
{
    if (!is_string(_uri) || _uri == "") throw "GMNFC: nfc_record_uri: the link is empty";
    var _starts = __nfc_uri_starts();
    var _code = 0;
    var _length = 0;
    for (var _i = 1; _i < array_length(_starts); _i++)
    {
        var _n = string_length(_starts[_i]);
        if (_n > _length && string_copy(_uri, 1, _n) == _starts[_i]) { _code = _i; _length = _n; }
    }
    var _p = nfc_text_to_bytes(string_delete(_uri, 1, _length));
    array_insert(_p, 0, _code);
    return __nfc_fill(__nfc_record("uri", 1, "U", _p));
}

/// Data of your game, under a name that only you use: "yourdomain.com:name"
/// @param {String} type_name
/// @param {String|Struct|Array} data text, a struct or array (stored as JSON), or { bytes: [...] }
/// @returns {Struct}
function nfc_record_data(_type_name, _data)
{
    _type_name = is_string(_type_name) ? string_lower(_type_name) : "";
    var _colon = string_pos(":", _type_name);
    if (!__nfc_is_plain(_type_name, 255) || _colon < 2 || _colon == string_length(_type_name) || string_pos("/", _type_name) > 0)
        throw "GMNFC: nfc_record_data: the name must look like \"yourdomain.com:name\"";
    return __nfc_fill(__nfc_record("data", 4, _type_name, __nfc_data_bytes(_data)));
}

/// Data with a MIME type, such as "application/json"
/// @param {String} mime
/// @param {String|Struct|Array} data
/// @returns {Struct}
function nfc_record_mime(_mime, _data)
{
    _mime = is_string(_mime) ? string_lower(_mime) : "";
    var _slash = string_pos("/", _mime);
    if (!__nfc_is_plain(_mime, 255) || _slash < 2 || _slash == string_length(_mime)) throw "GMNFC: nfc_record_mime: the type must look like \"application/json\"";
    return __nfc_fill(__nfc_record("mime", 2, _mime, __nfc_data_bytes(_data)));
}

/// Android opens this app for the tag, or its page in Google Play when it is not installed. Put it last in the message
/// @param {String} package_name such as "com.yourcompany.game"
/// @returns {Struct}
function nfc_record_android_app(_package_name)
{
    if (!__nfc_is_plain(_package_name, 255) || string_pos(".", _package_name) < 2) throw "GMNFC: nfc_record_android_app: that is no package name";
    return __nfc_fill(__nfc_record("android_app", 4, "android.com:pkg", nfc_text_to_bytes(_package_name)));
}

/// A link with a title (a "smart poster")
/// @param {String} uri
/// @param {String} title
/// @param {String} [lang]
/// @returns {Struct}
function nfc_record_poster(_uri, _title, _lang = "en")
{
    return __nfc_fill(__nfc_record("poster", 1, "Sp", nfc_ndef_encode([nfc_record_uri(_uri), nfc_record_text(_title, _lang)])));
}

/// Any record, for formats this script does not know
/// @param {Real} tnf 0 empty, 1 NFC Forum type, 2 MIME, 3 absolute link, 4 external, 5 unknown
/// @param {String} type_name
/// @param {Array<Real>} payload bytes
/// @param {String} [record_id]
/// @returns {Struct}
function nfc_record_raw(_tnf, _type_name, _payload, _record_id = "")
{
    if (!is_numeric(_tnf) || _tnf != floor(_tnf) || _tnf < 0 || _tnf > 5) throw "GMNFC: nfc_record_raw: tnf must be 0 to 5";
    if (!is_string(_type_name) || (_type_name != "" && !__nfc_is_plain(_type_name, 255))) throw "GMNFC: nfc_record_raw: the type is too long or has odd letters";
    if (!__nfc_is_bytes(_payload)) throw "GMNFC: nfc_record_raw: the payload must be an array of whole numbers from 0 to 255";
    if (!is_string(_record_id) || (_record_id != "" && !__nfc_is_plain(_record_id, 255))) throw "GMNFC: nfc_record_raw: the record id is too long or has odd letters";
    if (_tnf == 0 && (_type_name != "" || array_length(_payload) > 0 || _record_id != "")) throw "GMNFC: nfc_record_raw: an empty record has no type, id or payload";
    if (_tnf == 5 && _type_name != "") throw "GMNFC: nfc_record_raw: an unknown record has no type";
    if (_tnf >= 1 && _tnf <= 4 && _type_name == "") throw "GMNFC: nfc_record_raw: this kind of record needs a type";
    var _r = __nfc_record("unknown", _tnf, _type_name, __nfc_copy(_payload));
    _r.record_id = _record_id;
    return __nfc_fill(_r);
}

/// Reads the payload of a record into kind, text, lang, uri and title. Never throws: a payload that makes no sense
/// leaves kind = "unknown"
/// @ignore
function __nfc_fill(_r, _depth = 0)
{
    var _p = _r.payload;
    var _n = array_length(_p);
    _r.kind = "unknown";
    switch (_r.tnf)
    {
        case 0: _r.kind = "empty"; break;
        case 1:
            if (_r.type_name == "T" && _n >= 1)
            {
                var _l = _p[0] & 63;
                if (1 + _l > _n) break;
                _r.kind = "text";
                _r.lang = nfc_bytes_to_text(_p, 1, _l);
                _r.text = (_p[0] >= 128) ? __nfc_utf16_to_text(_p, 1 + _l) : nfc_bytes_to_text(_p, 1 + _l);
            }
            else if (_r.type_name == "U" && _n >= 1)
            {
                var _starts = __nfc_uri_starts();
                _r.kind = "uri";
                _r.uri = ((_p[0] < array_length(_starts)) ? _starts[_p[0]] : "") + nfc_bytes_to_text(_p, 1);
            }
            else if (_r.type_name == "Sp" && _depth == 0)
            {
                var _inside = __nfc_decode(_p, 1);
                if (!_inside.success) break;
                _r.records = _inside.records;
                for (var _i = 0; _i < array_length(_r.records); _i++)
                {
                    var _s = _r.records[_i];
                    if (_s.kind == "uri" && _r.uri == "") { _r.uri = _s.uri; _r.kind = "poster"; }
                    if (_s.kind == "text" && _r.title == "") { _r.title = _s.text; _r.lang = _s.lang; }
                }
            }
            break;
        case 2:
            _r.kind = "mime";
            _r.text = nfc_bytes_to_text(_p);
            break;
        case 3:
            _r.kind = "uri";
            _r.uri = _r.type_name;
            break;
        case 4:
            _r.kind = (_r.type_name == "android.com:pkg") ? "android_app" : "data";
            _r.text = nfc_bytes_to_text(_p);
            break;
    }
    return _r;
}

// ------------------------------------------------------------------------------------------------- messages and bytes

/// @ignore
function __nfc_check_records(_records)
{
    if (!is_array(_records)) return "the records must be an array";
    if (array_length(_records) > NFC_NDEF_MAX_RECORDS) return $"more than {NFC_NDEF_MAX_RECORDS} records";
    for (var _i = 0; _i < array_length(_records); _i++)
    {
        var _r = _records[_i];
        if (!is_struct(_r) || !struct_exists(_r, "tnf") || !struct_exists(_r, "type_name") || !struct_exists(_r, "payload") || !struct_exists(_r, "record_id"))
            return $"record {_i} was not made with nfc_record_...()";
        if (!__nfc_is_bytes(_r.payload)) return $"the payload of record {_i} is not an array of bytes";
    }
    return "";
}

/// How many bytes a message needs. The tag needs 2 to 5 bytes more for itself: compare with tag.capacity, which has
/// that taken off
/// @param {Array<Struct>} records
/// @returns {Real}
function nfc_ndef_size(_records)
{
    var _bad = __nfc_check_records(_records);
    if (_bad != "") throw "GMNFC: nfc_ndef_size: " + _bad;
    if (array_length(_records) == 0) return 3;
    var _size = 0;
    for (var _i = 0; _i < array_length(_records); _i++)
    {
        var _r = _records[_i];
        var _n = array_length(_r.payload);
        _size += 2 + ((_n < 256) ? 1 : 4) + string_length(_r.type_name) + ((_r.record_id != "") ? 1 + string_length(_r.record_id) : 0) + _n;
    }
    return _size;
}

/// The bytes of a message. No records: the empty message
/// @param {Array<Struct>} records
/// @returns {Array<Real>}
function nfc_ndef_encode(_records)
{
    var _bad = __nfc_check_records(_records);
    if (_bad != "") throw "GMNFC: nfc_ndef_encode: " + _bad;
    var _count = array_length(_records);
    if (_count == 0) return [0xD0, 0, 0];
    var _out = [];
    for (var _i = 0; _i < _count; _i++)
    {
        var _r = _records[_i];
        var _n = array_length(_r.payload);
        var _type = nfc_text_to_bytes(_r.type_name);
        var _id = nfc_text_to_bytes(_r.record_id);
        var _head = _r.tnf;
        if (_i == 0) _head |= 0x80;
        if (_i == _count - 1) _head |= 0x40;
        if (_n < 256) _head |= 0x10;
        if (array_length(_id) > 0) _head |= 0x08;
        array_push(_out, _head, array_length(_type));
        if (_n < 256) array_push(_out, _n);
        else array_push(_out, (_n >> 24) & 255, (_n >> 16) & 255, (_n >> 8) & 255, _n & 255);
        if (array_length(_id) > 0) array_push(_out, array_length(_id));
        __nfc_append(_out, _type);
        __nfc_append(_out, _id);
        __nfc_append(_out, _r.payload);
    }
    return _out;
}

/// Reads the bytes of a message. Never throws for damaged data: look at success
/// @param {Array<Real>} bytes
/// @returns {Struct} { success, error, message, records }
function nfc_ndef_decode(_bytes)
{
    if (!__nfc_is_bytes(_bytes)) return { success: false, error: NFCError.InvalidArgument, message: "not an array of bytes", records: [] };
    return __nfc_decode(_bytes, 0);
}

/// @ignore
function __nfc_decode_bad(_why) { return { success: false, error: NFCError.Damaged, message: _why, records: [] }; }

/// @ignore
function __nfc_decode(_b, _depth)
{
    var _n = array_length(_b);
    if (_n == 0) return { success: true, error: NFCError.Ok, message: "", records: [] };
    if (_n > NFC_NDEF_MAX_BYTES) return __nfc_decode_bad("the message is too long");
    var _records = [];
    var _at = 0;
    var _open = undefined; // a record that comes in pieces
    var _ended = false;
    while (_at < _n)
    {
        if (_ended) return __nfc_decode_bad("there is something after the last record");
        if (_at + 3 > _n) return __nfc_decode_bad("the message stops inside a record");
        var _head = _b[_at];
        var _tnf = _head & 7;
        var _type_length = _b[_at + 1];
        _at += 2;
        if (((_head & 0x80) != 0) != (_at == 2)) return __nfc_decode_bad("the mark of the first record is wrong");
        var _length = 0;
        if ((_head & 0x10) != 0) { _length = _b[_at]; _at += 1; }
        else
        {
            if (_at + 4 > _n) return __nfc_decode_bad("the message stops inside a record");
            _length = _b[_at] * 16777216 + _b[_at + 1] * 65536 + _b[_at + 2] * 256 + _b[_at + 3];
            _at += 4;
        }
        var _id_length = 0;
        if ((_head & 0x08) != 0)
        {
            if (_at >= _n) return __nfc_decode_bad("the message stops inside a record");
            _id_length = _b[_at];
            _at += 1;
        }
        if (_at + _type_length + _id_length + _length > _n) return __nfc_decode_bad("a record says it is longer than the message");
        var _type = nfc_bytes_to_text(_b, _at, _type_length);
        _at += _type_length;
        var _id = nfc_bytes_to_text(_b, _at, _id_length);
        _at += _id_length;
        var _payload = array_create(_length, 0);
        for (var _i = 0; _i < _length; _i++) _payload[_i] = _b[_at + _i];
        _at += _length;
        var _chunk = (_head & 0x20) != 0;
        _ended = (_head & 0x40) != 0;
        if (_ended && _chunk) return __nfc_decode_bad("the last record is not complete");
        if (!is_undefined(_open))
        {
            if (_tnf != 6 || _type_length != 0 || _id_length != 0) return __nfc_decode_bad("a record in pieces is mixed up");
            __nfc_append(_open.payload, _payload);
            if (_chunk) continue;
            array_push(_records, __nfc_fill(_open, _depth));
            _open = undefined;
            continue;
        }
        if (_tnf == 6) return __nfc_decode_bad("a piece without its record");
        if (_tnf == 0 && (_type_length + _id_length + _length) != 0) return __nfc_decode_bad("an empty record that is not empty");
        if (_tnf == 5 && _type_length != 0) return __nfc_decode_bad("an unknown record with a type");
        if (_tnf >= 1 && _tnf <= 4 && _type_length == 0) return __nfc_decode_bad("a record without a type");
        if (array_length(_records) >= NFC_NDEF_MAX_RECORDS) return __nfc_decode_bad("too many records");
        var _r = __nfc_record("unknown", _tnf, _type, _payload);
        _r.record_id = _id;
        if (_chunk) { _open = _r; continue; }
        array_push(_records, __nfc_fill(_r, _depth));
    }
    if (!_ended) return __nfc_decode_bad("the last record is missing");
    if (array_length(_records) == 1 && _records[0].kind == "empty") _records = [];
    return { success: true, error: NFCError.Ok, message: "", records: _records };
}

// --------------------------------------------------------------------------------------------------- using records

/// The first record of a kind ("text", "uri", "data", "mime", "poster", "android_app"), or undefined
/// @param {Array<Struct>} records
/// @param {String} kind
/// @param {String} [type_name] for data and mime: only this type
/// @returns {Struct|Undefined}
function nfc_records_find(_records, _kind, _type_name = "")
{
    _type_name = string_lower(_type_name);
    for (var _i = 0; _i < array_length(_records); _i++)
    {
        var _r = _records[_i];
        if (_r.kind == _kind && (_type_name == "" || string_lower(_r.type_name) == _type_name)) return _r;
    }
    return undefined;
}

/// The struct or array that a data or mime record holds as JSON, or undefined. Anyone can write a tag: check every
/// value before you use it
/// @param {Struct} record
/// @returns {Any}
function nfc_record_get_json(_record)
{
    if (!is_struct(_record) || (_record.kind != "data" && _record.kind != "mime")) return undefined;
    var _first = string_char_at(_record.text, 1);
    if (_first != "{" && _first != "[") return undefined;
    var _deep = 0; // a tag full of "[[[[" must not break the JSON reader
    for (var _i = 0; _i < array_length(_record.payload); _i++)
    {
        var _c = _record.payload[_i];
        if (_c == 91 || _c == 123) { _deep += 1; if (_deep > 32) return undefined; }
        else if (_c == 93 || _c == 125) _deep -= 1;
    }
    try { return json_parse(_record.text); }
    catch (_e) { return undefined; }
}

/// True for a plain http or https link. Still ask the player before you open a link from a tag
/// @param {String} uri
/// @returns {Bool}
function nfc_uri_is_web(_uri)
{
    if (!is_string(_uri) || !__nfc_is_plain(_uri, 2048)) return false;
    var _l = string_lower(_uri);
    return (string_pos("https://", _l) == 1 && string_length(_l) > 8) || (string_pos("http://", _l) == 1 && string_length(_l) > 7);
}

/// array_equals() says "different" for equal bytes on HTML5 when one of them came out of a bit operator
/// @ignore
function __nfc_same_bytes(_a, _b)
{
    var _n = array_length(_a);
    if (_n != array_length(_b)) return false;
    for (var _i = 0; _i < _n; _i++)
    {
        if (_a[_i] != _b[_i]) return false;
    }
    return true;
}
