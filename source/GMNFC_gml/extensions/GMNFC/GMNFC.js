/*
 * GMNFC 1.0.0 - NFC tags for GameMaker HTML5 games, through Web NFC (NDEFReader). Today that is Chrome on Android, on a
 * page with https that is not inside another page's frame.
 * These functions are for scripts/GMNFC_functions, not for games. The events wait here until the game's next frame, as the
 * JSON texts that source/spec.gmidl describes.
 */
var GMNFC_state = (function () {
  "use strict";
  var OK = 0, UNSUPPORTED = -1, OFF = -3, NO_PERMISSION = -4, NEEDS_PRESS = -5, TAG_LOST = -8, READ_ONLY = -11, INVALID = -14, IO_ERROR = -20;
  var WAIT = 8000;                 // a write waits this long for the tag
  var S = { events: [], scan: null, tag: 0 };

  function emit(e) { S.events.push(JSON.stringify(e)); }
  function hex(serial) { return String(serial || "").replace(/[^0-9a-f]/gi, "").toLowerCase(); }

  function why() {
    if (!window.isSecureContext) return "NFC needs a page with https";
    if (!("NDEFReader" in window)) return "this browser has no NFC: only Chrome on Android does";
    if (window.top !== window) return "NFC does not work inside another page's frame";
    return "";
  }

  // ---- bytes and records: Web NFC speaks in records, the game's script in the bytes of a message
  function toBase64(bytes) { var s = ""; for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]); return btoa(s); }
  function fromBase64(text) { var s = atob(text), b = new Uint8Array(s.length); for (var i = 0; i < s.length; i++) b[i] = s.charCodeAt(i); return b; }
  function ascii(text) { return new TextEncoder().encode(text || ""); }
  function view(data) { return data ? new Uint8Array(data.buffer, data.byteOffset, data.byteLength) : new Uint8Array(0); }
  function join(parts) {
    var n = 0, at = 0;
    parts.forEach(function (p) { n += p.length; });
    var out = new Uint8Array(n);
    parts.forEach(function (p) { out.set(p, at); at += p.length; });
    return out;
  }

  function encodeMessage(message) {
    var records = message && message.records ? message.records : [];
    if (!records.length) return new Uint8Array([0xD0, 0, 0]);
    return join(records.map(function (r, i) {
      var tnf, type = "", payload = view(r.data), t = r.recordType;
      if (t === "empty") { tnf = 0; payload = new Uint8Array(0); }
      else if (t === "text") {
        tnf = 1; type = "T";
        var lang = ascii(r.lang || "en");
        payload = join([new Uint8Array([lang.length | (/^utf-16/i.test(r.encoding || "") ? 0x80 : 0)]), lang, payload]);
      }
      else if (t === "url") { tnf = 1; type = "U"; payload = join([new Uint8Array([0]), payload]); }
      else if (t === "smart-poster") { tnf = 1; type = "Sp"; }
      else if (t === "absolute-url") { tnf = 3; type = new TextDecoder().decode(payload); payload = new Uint8Array(0); }
      else if (t === "mime") { tnf = 2; type = r.mediaType || "application/octet-stream"; }
      else if (t === "unknown") tnf = 5;
      else if (t.charAt(0) === ":") { tnf = 1; type = t.substring(1); }
      else { tnf = 4; type = t; }
      var name = ascii(type), id = ascii(r.id), n = payload.length;
      var head = tnf | (i === 0 ? 0x80 : 0) | (i === records.length - 1 ? 0x40 : 0) | (n < 256 ? 0x10 : 0) | (id.length ? 8 : 0);
      return join([new Uint8Array([head, name.length]), new Uint8Array(n < 256 ? [n] : [n >>> 24, n >>> 16 & 255, n >>> 8 & 255, n & 255]),
        new Uint8Array(id.length ? [id.length] : []), name, id, payload]);
    }));
  }

  // The script has made these bytes itself, so they are in order: no chunks, no broken lengths
  var STARTS = ["", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:", "ftp://anonymous:anonymous@", "ftp://ftp.", "ftps://", "sftp://",
    "smb://", "nfs://", "ftp://", "dav://", "news:", "telnet://", "imap:", "rtsp://", "urn:", "pop:", "sip:", "sips:", "tftp:", "btspp://", "btl2cap://",
    "btgoep://", "tcpobex://", "irdaobex://", "file://", "urn:epc:id:", "urn:epc:tag:", "urn:epc:pat:", "urn:epc:raw:", "urn:epc:", "urn:nfc:"];
  function decodeRecords(b) {
    var out = [], at = 0, text = new TextDecoder();
    while (at < b.length) {
      var head = b[at], typeLength = b[at + 1], n;
      at += 2;
      if (head & 0x10) n = b[at++];
      else { n = b[at] * 16777216 + b[at + 1] * 65536 + b[at + 2] * 256 + b[at + 3]; at += 4; }
      var idLength = head & 8 ? b[at++] : 0;
      var type = text.decode(b.subarray(at, at += typeLength)), id = text.decode(b.subarray(at, at += idLength)), p = b.slice(at, at += n), r;
      switch (head & 7) {
        case 0: r = { recordType: "empty" }; break;
        case 1:
          if (type === "T") { var l = p[0] & 63; r = { recordType: "text", lang: text.decode(p.subarray(1, 1 + l)), encoding: p[0] & 0x80 ? "utf-16" : "utf-8", data: p.slice(1 + l) }; }
          else if (type === "U") r = { recordType: "url", data: (STARTS[p[0]] || "") + text.decode(p.subarray(1)) };
          else if (type === "Sp") r = { recordType: "smart-poster", data: { records: decodeRecords(p) } };
          else throw new TypeError("a browser can't write a record of the type " + type);
          break;
        case 2: r = { recordType: "mime", mediaType: type, data: p }; break;
        case 3: r = { recordType: "absolute-url", data: type }; break;
        case 4: r = { recordType: type, data: p }; break;
        default: r = { recordType: "unknown", data: p };
      }
      if (id) r.id = id;
      out.push(r);
    }
    return out;
  }

  // ---- scanning
  function code(e) {
    switch (e && e.name) {
      case "NotAllowedError": return navigator.userActivation && !navigator.userActivation.hasBeenActive ? NEEDS_PRESS : NO_PERMISSION;
      case "SecurityError": case "InvalidStateError": return NEEDS_PRESS;
      case "NotSupportedError": return UNSUPPORTED;
      case "NotReadableError": return OFF;
      case "AbortError": case "TimeoutError": return TAG_LOST;
      case "TypeError": case "SyntaxError": return INVALID;
      default: return IO_ERROR;
    }
  }

  function tagEvent(serial, bytes, error, message) {
    S.tag++;
    emit({ what: "tag", tag: S.tag, uid: hex(serial), kind: 0, ndef: "ndef", capacity: 0, writable: true, can_lock: "makeReadOnly" in window.NDEFReader.prototype,
      pages: false, has_data: true, data: toBase64(bytes), error: error, message: message });
  }

  function start() {
    var scan = { stop: new AbortController(), reader: null };
    S.scan = scan;
    function live() { return S.scan === scan; }
    function failed(e) {
      if (!live()) return;
      S.scan = null;
      emit({ what: "stopped", error: code(e), message: String(e && e.message || e) });
    }
    try {
      scan.reader = new window.NDEFReader();
      scan.reader.onreading = function (e) {
        if (!live()) return;
        try { tagEvent(e.serialNumber, encodeMessage(e.message), OK, ""); }
        catch (x) { tagEvent(e.serialNumber, new Uint8Array(0), -13, "the message could not be read: " + x.message); }
      };
      scan.reader.onreadingerror = function () { // a tag without NDEF, or a card that is none of our business: browsers don't tell which
        if (live()) emit({ what: "refused" });
      };
      scan.reader.scan({ signal: scan.stop.signal }).then(null, failed);
    } catch (e) { failed(e); }
  }

  function stop() {
    var scan = S.scan;
    S.scan = null;
    S.events = [];
    if (scan) scan.stop.abort();
  }

  function request(number, op, tag, data) {
    var scan = S.scan;
    function answer(error, message) { if (S.scan === scan) emit({ what: "answer", number: number, error: error, message: message, data: "" }); }
    if (!scan) return;
    if (tag !== S.tag) return answer(TAG_LOST, "another tag is there now");
    var limit = new AbortController(), timer = setTimeout(function () { limit.abort(); }, WAIT), p;
    scan.stop.signal.addEventListener("abort", function () { limit.abort(); });
    try {
      if (op === "write") p = scan.reader.write({ records: decodeRecords(fromBase64(data)) }, { overwrite: true, signal: limit.signal });
      else if (op === "lock" && scan.reader.makeReadOnly) p = scan.reader.makeReadOnly({ signal: limit.signal });
      else { clearTimeout(timer); return answer(UNSUPPORTED, "browsers can't do that"); }
    } catch (e) { clearTimeout(timer); return answer(code(e), String(e.message || e)); }
    p.then(function () { clearTimeout(timer); answer(OK, ""); }, function (e) {
      clearTimeout(timer);
      if (e.name === "NotSupportedError") return answer(READ_ONLY, "the tag is read-only or can't hold NDEF messages");
      answer(code(e), code(e) === TAG_LOST ? "the tag was taken away" : String(e.message || e));
    });
  }

  function info() {
    var no = why(), can = !no;
    return JSON.stringify({ supported: can, has_reader: can, enabled: can, backend: "Web NFC", shows_sheet: false, needs_press: true, tells_lost: false, can_use_pages: false,
      can_make_read_only: can && "makeReadOnly" in window.NDEFReader.prototype, can_verify: false, readers: [], message: no });
  }

  return { info: info, start: start, stop: stop, request: request, take: function () { return S.events.length ? S.events.shift() : ""; } };
})();

function __nfc_web_info() { return GMNFC_state.info(); }
function __nfc_web_start() { GMNFC_state.start(); return 0; }
function __nfc_web_stop() { GMNFC_state.stop(); return 0; }
function __nfc_web_take() { return GMNFC_state.take(); }
function __nfc_web_request(number, op, tag, data) { GMNFC_state.request(number, op, tag, data); return 0; }
