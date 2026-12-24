// The self-test: every check of GMNFC that a program can do. new NfcTests() runs the checks that need no waiting, then
// step() once per frame until it returns true. list holds { name, pass, detail }, info holds lines of text.
// The kinds, marked in each name:
//   [ndef]    the message format, against bytes from the standard's own examples
//   [args]    wrong arguments
//   [reader] [phone] [browser]   the pretend reader in its three styles
//   [real]    what this device answers. No tag is needed, so little can be checked
//   [card]    a tag lies on the real reader (a virtual card in our tests): only with the word "card" in GMNFC_AUTOTEST or
//             in the page's address. IT WRITES ON THE TAG AND LOCKS IT FOR EVER.

#macro NFC_TEST_TYPE "kaguva.com:test"

function NfcTests(_card = false) constructor
{
    with_card = _card;
    list = [];
    info = [];
    steps = [];      // { name, run, wait, type, after }
    index = -1;
    started = 0;
    frames = 0;
    state = 0;       // 0 next step, 1 waiting
    answers = [];    // results of requests
    events = [];     // events of the scan
    asked = 0;       // requests with a callback
    answered = 0;
    in_call = false;
    tag = undefined; // the last tag that was found
    sim = undefined; // the pretend tag
    v = {};          // what one step leaves for a later one
    sum = 7;         // a checksum over everything that must be the same on every platform
    seed = 12345;

    static check = function(_name, _pass, _detail = "")
    {
        array_push(list, { name: _name, pass: bool(_pass), detail: string(_detail) });
        return _pass;
    };
    static equal = function(_name, _got, _want)
    {
        var _a = string(_got);
        var _b = string(_want);
        return check(_name, _a == _b, (_a == _b) ? string_copy(_a, 1, 80) : $"got {string_copy(_a, 1, 200)}, want {string_copy(_b, 1, 200)}");
    };
    static note = function(_text) { array_push(info, _text); };
    static failed = function()
    {
        var _n = 0;
        for (var _i = 0; _i < array_length(list); _i++) if (!list[_i].pass) _n += 1;
        return _n;
    };
    /// The same numbers on every platform
    static dice = function(_n)
    {
        seed = (seed * 1103 + 12345) % 1000003;
        return seed % _n;
    };
    static add_sum = function(_bytes) { for (var _i = 0; _i < array_length(_bytes); _i++) sum = (sum * 31 + _bytes[_i]) % 1000003; };
    static on_event = function(_e) { if (in_call) check("no event inside the call itself", false); array_push(events, _e); };
    /// A callback for a request
    static cb = function()
    {
        asked += 1;
        return method(self, function(_r) { if (in_call) check("no answer inside the call itself", false); answered += 1; array_push(answers, _r); });
    };

    // ------------------------------------------------------------------------------------------------------- the steps

    /// Does something and goes on at once
    static act = function(_name, _run) { array_push(steps, { name: _name, run: method(self, _run), wait: "none", type: 0, after: undefined }); };
    /// Does something and waits for one event of this type
    static event = function(_name, _type, _run, _after = undefined)
    {
        array_push(steps, { name: _name, run: method(self, _run), wait: "event", type: _type, after: is_undefined(_after) ? undefined : method(self, _after) });
    };
    /// Asks and waits for the answer. _error: the answer that is wanted
    static ask = function(_name, _error, _run, _after = undefined)
    {
        array_push(steps, { name: _name, run: method(self, _run), wait: "answer", type: _error, after: is_undefined(_after) ? undefined : method(self, _after) });
    };
    /// Lets some frames pass, in which nothing may happen
    static quiet = function(_name, _run) { array_push(steps, { name: _name, run: method(self, _run), wait: "quiet", type: 0, after: undefined }); };

    static step = function()
    {
        if (state == 0)
        {
            index += 1;
            if (index >= array_length(steps))
            {
                equal("every request was answered exactly once", answered, asked);
                equal("no event was left over", array_length(events), 0);
                return true;
            }
            var _s = steps[index];
            started = get_timer();
            frames = 0;
            in_call = true;
            _s.run();
            in_call = false;
            state = 1;
            if (_s.wait == "none") { state = 0; return false; }
        }
        var _w = steps[index];
        frames += 1;
        if (_w.wait == "quiet")
        {
            if (frames < 15) return false;
            check(_w.name, array_length(events) == 0 && array_length(answers) == 0, (array_length(events) > 0) ? $"event {events[0].type} {events[0].message}" : "");
            state = 0;
            return false;
        }
        var _queue = (_w.wait == "event") ? events : answers;
        if (array_length(_queue) == 0)
        {
            if (get_timer() - started < 15 * 1000000) return false;
            check(_w.name + ": something within 15 seconds", false);
            if (_w.wait == "answer") answered += 1;
            state = 0;
            return false;
        }
        state = 0;
        var _r = _queue[0];
        array_delete(_queue, 0, 1);
        if (_w.wait == "event")
        {
            if (!check(_w.name, _r.type == _w.type, $"event {_r.type} {_r.error_name} {_r.message}")) return false;
            if (_r.type == NFCEvent.TagFound) tag = _r.tag;
        }
        else if (!check(_w.name, _r.error == _w.type && _r.success == (_w.type == NFCError.Ok), $"{_r.error_name} {_r.message}")) return false;
        if (!is_undefined(_w.after)) _w.after(_r, _w.name);
        return false;
    };

    // --------------------------------------------------------------------------------------------------- [ndef], [args]

    static hex = function(_records) { return nfc_bytes_to_hex(nfc_ndef_encode(_records)); };
    static read = function(_hex) { return nfc_ndef_decode(nfc_hex_to_bytes(_hex)); };
    static throws = function(_name, _f)
    {
        var _text = "";
        try { _f(); }
        catch (_e) { _text = is_string(_e) ? _e : string(_e[$ "message"]); }
        check("[args] " + _name + " is refused at once", string_pos("GMNFC: ", _text) > 0, _text);
    };

    static formats = function()
    {
        equal("[ndef] a web link", hex([nfc_record_uri("http://www.nfc.com")]), "d101085501" + "6e66632e636f6d");
        equal("[ndef] a phone number", hex([nfc_record_uri("tel:+35891234567")]), "d1010d5505" + "2b3335383931323334353637");
        equal("[ndef] a text", hex([nfc_record_text("Hello, World!")]), "d101105402656e" + "48656c6c6f2c20576f726c6421");
        equal("[ndef] an Android app", hex([nfc_record_android_app("com.a.b")]), "d40f07" + "616e64726f69642e636f6d3a706b67" + "636f6d2e612e62");
        equal("[ndef] a link and a text", hex([nfc_record_uri("https://a.b"), nfc_record_text("x", "de")]), "91010455" + "04612e62" + "51010454" + "02646578");
        equal("[ndef] the empty message", hex([]), "d00000");
        equal("[ndef] data of a game", hex([nfc_record_data("K.com:a", { bytes: [1, 2, 255] })]), "d40703" + "6b2e636f6d3a61" + "0102ff");
        equal("[ndef] a record with an id", hex([nfc_record_raw(1, "T", [0, 65], "i")]), "d9010201" + "54" + "69" + "0041");
        equal("[ndef] a mime type", hex([nfc_record_mime("a/b", "hi")]), "d20302" + "612f62" + "6869");

        var _long = array_create(300, 9);
        var _bytes = nfc_ndef_encode([nfc_record_raw(5, "", _long)]);
        equal("[ndef] a long record uses four length bytes", nfc_bytes_to_hex([_bytes[0], _bytes[1], _bytes[2], _bytes[3], _bytes[4], _bytes[5]]), "c5000000012c");
        equal("[ndef] the size of a long record", nfc_ndef_size([nfc_record_raw(5, "", _long)]), array_length(_bytes));
        equal("[ndef] a long record comes back", array_length(nfc_ndef_decode(_bytes).records[0].payload), 300);

        var _odd = "Ñandú, 日本, " + "😀!";
        var _r = nfc_ndef_decode(nfc_ndef_encode([nfc_record_text(_odd, "es-MX"), nfc_record_data("k.com:save", { hero: "Zoë", level: 7, items: [1, 2] }),
            nfc_record_poster("https://www.kaguva.com/a?b=1", _odd, "ja"), nfc_record_uri("mygame://open/7")])).records;
        equal("[ndef] four records come back", array_length(_r), 4);
        equal("[ndef] text with accents, Japanese and an emoji", _r[0].text, _odd);
        equal("[ndef] its language", _r[0].lang, "es-MX");
        equal("[ndef] its bytes", nfc_bytes_to_hex(nfc_text_to_bytes("😀")), "f09f9880");
        var _j = nfc_record_get_json(_r[1]);
        equal("[ndef] a struct in a record", _j.hero + string(_j.level) + string(_j.items[1]), "Zoë72");
        equal("[ndef] short numbers in JSON", nfc_record_data("k.com:a", { n: [4, 2.5, -10, "1.0,\"2.0]"] }).text, "{\"n\":[4,2.5,-10,\"1.0,\\\"2.0]\"]}");
        equal("[ndef] a poster", $"{_r[2].kind} {_r[2].uri} {_r[2].title}", "poster https://www.kaguva.com/a?b=1 " + _odd);
        equal("[ndef] a link of one's own", _r[3].uri, "mygame://open/7");
        check("[ndef] looking for records", nfc_records_find(_r, "data", "K.COM:save") == _r[1] && is_undefined(nfc_records_find(_r, "data", "k.com:x")) && nfc_records_find(_r, "uri") == _r[3]);
        equal("[ndef] UTF-16 text", read("d101095482656e" + "feff00e90041").records[0].text, "éA");
        equal("[ndef] UTF-16 text, small end first", read("d101095482656e" + "fffee9004100").records[0].text, "éA");
        equal("[ndef] an emoji in UTF-16", nfc_bytes_to_hex(nfc_text_to_bytes(read("d101075482656e" + "d83dde00").records[0].text)), "f09f9880");
        equal("[ndef] bytes that are no text", nfc_bytes_to_text([65, 0xFF, 0xC0, 0x80, 66, 0xED, 0xA0, 0x80, 0]), "A???B????");
        equal("[ndef] a piece without its start", read("f60001" + "61").error, NFCError.Damaged);
        var _p = read("b1010255" + "0461" + "36000162" + "56000163");
        equal("[ndef] a link in three pieces", _p.success ? _p.records[0].uri : _p.message, "https://abc");
        equal("[ndef] nothing at all is the empty message", nfc_ndef_decode([]).success, true);
        equal("[ndef] an empty record is no record", array_length(read("d00000").records), 0);
        equal("[ndef] a broken text stays readable as bytes", read("d101025405" + "41").records[0].kind, "unknown");
        equal("[ndef] an unknown start of a link", read("d1010255ff" + "61").records[0].uri, "a");
        var _bad = ["d1", "d101", "d10105", "d10105550461", "51010255" + "0061", "d1010255" + "006100", "c101ffffffff55", "f1010255" + "0061", "d600", "d60000", "d001005500", "d5010055", "91010255" + "0061", "d1000100", "9101025500619101025500615101025500" + "61",
            "b10102550061560101" + "5562"];
        for (var _i = 0; _i < array_length(_bad); _i++) equal($"[ndef] damaged {_i}: {_bad[_i]}", read(_bad[_i]).error, NFCError.Damaged);
        equal("[ndef] a decode of something else", nfc_ndef_decode("d1").error, NFCError.InvalidArgument);
        equal("[ndef] deep JSON is refused", nfc_record_get_json(nfc_record_data("k.com:a", string_repeat("[", 5000))), undefined);
        equal("[ndef] JSON that is none", nfc_record_get_json(nfc_record_data("k.com:a", "{no")), undefined);
        equal("[ndef] JSON of a text record", nfc_record_get_json(nfc_record_text("{}")), undefined);
        check("[ndef] web links", nfc_uri_is_web("HTTPS://a.b") && !nfc_uri_is_web("http://") && !nfc_uri_is_web("javascript:x") && !nfc_uri_is_web("https://a b") && !nfc_uri_is_web(5));
        equal("[ndef] hexadecimal text", nfc_bytes_to_hex(nfc_hex_to_bytes("04:A1 ff-00"), ":"), "04:a1:ff:00");
        check("[ndef] wrong hexadecimal text", is_undefined(nfc_hex_to_bytes("0g")) && is_undefined(nfc_hex_to_bytes("123")));
        var _starts = __nfc_uri_starts();
        var _good = array_length(_starts) == 36;
        for (var _i = 1; _i < 36; _i++) // a longer start may fit better: only the link must come back
        {
            var _u = nfc_ndef_decode(nfc_ndef_encode([nfc_record_uri(_starts[_i] + "x")])).records[0];
            if (_u.uri != _starts[_i] + "x" || _u.payload[0] != _i) _good = false;
        }
        check("[ndef] each of the 35 short starts of links", _good);
        equal("[ndef] base64, all letters", nfc_bytes_to_hex(__nfc_from_base64("+/09AZaz")), "fbfd3d0196b3");
        for (var _n = 0; _n < 10; _n++)
        {
            var _in = array_create(_n, 0);
            for (var _i = 0; _i < _n; _i++) _in[_i] = (_i * 83 + 251) & 255;
            if (!__nfc_same_bytes(__nfc_from_base64(__nfc_to_base64(_in)), _in)) check($"[ndef] base64 of {_n} bytes", false);
        }
    };

    static wrong_use = function()
    {
        throws("a text with a wrong language", function() { nfc_record_text("a", "no good"); });
        throws("an empty link", function() { nfc_record_uri(""); });
        throws("a data name without a domain", function() { nfc_record_data("save", "x"); });
        throws("a data name with nothing after the colon", function() { nfc_record_data("a.com:", "x"); });
        throws("data that can't be stored", function() { nfc_record_data("a.com:b", undefined); });
        throws("bytes above 255", function() { nfc_record_data("a.com:b", { bytes: [256] }); });
        throws("a wrong mime type", function() { nfc_record_mime("json", "x"); });
        throws("a wrong package name", function() { nfc_record_android_app("game"); });
        throws("an unknown tnf", function() { nfc_record_raw(6, "a", []); });
        throws("a raw record without its type", function() { nfc_record_raw(1, "", []); });
        throws("records that are none", function() { nfc_ndef_encode([{ a: 1 }]); });
        throws("a scan without a function", function() { nfc_scan_start("x"); });
        throws("a scan with wrong options", function() { nfc_scan_start(function(_e) { }, 5); });
        throws("a launch function that is none", function() { nfc_launch_listen("x"); });
        throws("a callback that is none", function() { nfc_ndef_read(undefined, "x"); });
        throws("a pretend tag that doesn't exist", function() { nfc_simulator_tag("NTAG999"); });
        throws("a pretend style that doesn't exist", function() { nfc_simulator_start("tv"); });
        throws("too much for a pretend tag", function() { nfc_simulator_tag("NTAG213", { bytes: array_create(139, 0) }); });
        equal("[args] version", nfc_get_version(), "1.0.0");
        var _ok = nfc_error_name(-98) == "Unknown" && nfc_error_name("x") == "Unknown";
        for (var _i = -20; _i <= 0; _i++) if (_i != -20 && nfc_error_name(_i) == "Unknown") _ok = false;
        check("[args] every error has a name", _ok && nfc_error_name(-20) == "IOError");
        equal("[args] no tag, no scan", $"{nfc_get_tag()} {nfc_is_scanning()}", $"undefined {false}");
        nfc_scan_stop(); // nothing runs: nothing happens
        nfc_simulator_take_away();
        nfc_simulator_stop();
        check("[args] the warning is clear", string_pos("never be undone", nfc_read_only_warning()) > 0);
    };

    /// Damaged data must never stop the game: thousands of messages and tag memories with random changes
    static fuzz = function()
    {
        var _base = nfc_ndef_encode([nfc_record_uri("https://kaguva.com"), nfc_record_text("Hello"), nfc_record_poster("tel:1", "x"), nfc_record_data("a.b:c", "{\"a\":[1]}")]);
        var _good = 0;
        var _same = true;
        for (var _i = 0; _i < 1200; _i++)
        {
            var _b = __nfc_copy(_base);
            repeat (1 + dice(3)) { var _at = dice(array_length(_b)); _b[_at] = dice(256); }
            if (dice(4) == 0) array_resize(_b, dice(array_length(_b)));
            var _d = nfc_ndef_decode(_b);
            sum = (sum * 31 + array_length(_d.records) * 2 + _d.success) % 1000003;
            if (!_d.success) continue;
            _good += 1;
            for (var _k = 0; _k < array_length(_d.records); _k++) nfc_record_get_json(_d.records[_k]);
            // what was read can be written again, and reads the same
            var _e = nfc_ndef_encode(_d.records);
            var _again = nfc_ndef_decode(_e);
            if (!_again.success || array_length(_again.records) != array_length(_d.records)) _same = false;
        }
        check("[ndef] 1200 damaged messages: no crash", _good > 100 && _good < 1150, $"{_good} could still be read");
        check("[ndef] what could be read can be written again", _same);
        var _found = 0;
        for (var _i = 0; _i < 1200; _i++)
        {
            var _mem = array_create(4 + dice(60), 0);
            for (var _k = 0; _k < array_length(_mem); _k++)
            {
                var _three = dice(3) == 0;
                var _byte = dice(24);
                if (dice(9) == 0) _byte *= 10;
                _mem[_k] = _three ? 3 : _byte;
            }
            var _f = __nfc_t2_find(_mem, array_length(_mem));
            if (_f.state == "found") { _found += 1; if (_f.at + _f.head + _f.length > array_length(_mem)) check("[ndef] a block inside the memory", false); }
            sum = (sum * 31 + _f.at + 2 + _f.length) % 1000003;
        }
        check("[ndef] 1200 random tag memories: no crash", _found > 50, $"a message in {_found}");
    };

    // ------------------------------------------------------------------------------------------------- the pretend reader

    static bytes_of = function(_n) { var _a = array_create(_n, 0); for (var _i = 0; _i < _n; _i++) _a[_i] = (_i * 7 + _n) & 255; return _a; };
    /// One record whose message has exactly _size bytes (from 3 on)
    static message_of = function(_size)
    {
        return [nfc_record_raw(5, "", bytes_of((_size - 3 < 256) ? _size - 3 : _size - 6))];
    };
    static scan = function() { equal("the scan starts", nfc_scan_start(method(self, on_event)), NFCError.Ok); };

    /// Starts the pretend reader in a style and scans
    static open = function(_style)
    {
        var _me = self;
        array_push(steps, { name: "", wait: "none", type: 0, after: undefined, run: method({ t: _me, s: _style }, function()
        {
            nfc_simulator_start(s);
            t.scan();
        }) });
    };
    static close = function(_style)
    {
        event($"[{_style}] the scan ends", NFCEvent.ScanStopped, function() { nfc_scan_stop(); }, function(_e)
        {
            equal("the scan ended because the game wanted it", _e.error, NFCError.Ok);
            nfc_simulator_stop();
            check("the pretend reader is gone", !nfc_simulator_is_running() && !nfc_is_scanning());
        });
    };
    /// Holds a new pretend tag there
    static tap = function(_name, _kind, _options, _after = undefined)
    {
        var _me = self;
        array_push(steps, { name: _name, wait: "event", type: NFCEvent.TagFound, after: is_undefined(_after) ? undefined : method(self, _after),
            run: method({ t: _me, k: _kind, o: _options }, function() { t.sim = nfc_simulator_tag(k, o); t.tap_again(); }) });
    };
    static tap_again = function() { if (!nfc_simulator_tap(sim)) check("the pretend tag was taken", false); };
    static away = function(_style) { event($"[{_style}] the tag is gone", NFCEvent.TagLost, function() { nfc_simulator_take_away(); }, function(_e) { check("the lost tag is the one that was there", _e.tag == tag && !tag.present); }); };

    /// The checks that hold for the reader and the phone alike
    static both = function(_style)
    {
        var _s = $"[{_style}] ";
        act("", function() { v.first = undefined; });
        quiet(_s + "a scan without a tag is quiet", function() { equal("a second scan", nfc_scan_start(method(self, on_event)), NFCError.Busy); });
        tap(_s + "an NTAG213 with a text", "NTAG213", { records: [nfc_record_text("Hi")], uid: "04112233445566" }, function(_e, _n)
        {
            equal(_n + ": id", tag.uid, "04112233445566");
            equal(_n + ": kind", tag.kind, NFCKind.Type2);
            equal(_n + ": text", tag.records[0].text, "Hi");
            equal(_n + ": room", tag.capacity, 137);
            check(_n + ": flags", tag.present && tag.has_ndef && tag.writable && tag.can_make_read_only && tag.has_pages && tag.simulated && !tag.uid_is_random && !tag.is_blank);
            check(_n + ": nfc_get_tag", nfc_get_tag() == tag);
        });
        ask(_s + "write two records", NFCError.Ok, function() { nfc_ndef_write(tag, [nfc_record_data(NFC_TEST_TYPE, { hp: 3 }), nfc_record_uri("https://kaguva.com")], cb()); }, function(_r, _n)
        {
            check(_n + ": read back and compared", _r.verified);
            equal(_n + ": the tag struct has them", array_length(tag.records), 2);
            equal(_n + ": on the tag", nfc_record_get_json(nfc_simulator_look(sim).records[0]).hp, 3);
            add_sum(sim.mem);
        });
        ask(_s + "one request at a time", NFCError.Busy, function()
        {
            nfc_ndef_read(tag, method(self, function(_r) { v.first = _r; }));
            equal("the second request says so at once", nfc_ndef_read(tag, cb()), NFCError.Busy);
        });
        quiet(_s + "the first request goes on", function() { });
        act("", function() { check("the first request was answered", is_struct(v.first) && v.first.success && array_length(v.first.records) == 2); });
        ask(_s + "too big a message", NFCError.TooBig, function() { nfc_ndef_write(tag, message_of(138), cb()); }, function(_r, _n) { equal(_n + ": the tag is untouched", array_length(nfc_simulator_look(sim).records), 2); });
        ask(_s + "exactly full", NFCError.Ok, function() { nfc_ndef_write(tag, message_of(137), cb()); }, function(_r, _n)
        {
            check(_n + ": the last page is used", sim.mem[159] != 0);
            equal(_n + ": the lock page is untouched", sim.mem[160] + sim.mem[161], 0);
        });
        ask(_s + "empty the tag", NFCError.Ok, function() { nfc_ndef_erase(tag, cb()); }, function(_r, _n) { equal(_n, array_length(tag.records) + array_length(nfc_simulator_look(sim).records), 0); });
        ask(_s + "read pages", NFCError.Ok, function() { nfc_pages_read(tag, 0, 5, cb()); }, function(_r, _n) { equal(_n, nfc_bytes_to_hex([_r.bytes[0], _r.bytes[1], _r.bytes[12], array_length(_r.bytes)]), "0411e114"); });
        ask(_s + "write pages", NFCError.Ok, function() { nfc_pages_write(tag, 20, [1, 2, 3, 4, 5, 6, 7, 8], cb()); }, function(_r, _n) { check(_n, _r.verified && sim.mem[80] == 1 && sim.mem[87] == 8); });
        ask(_s + "the lock page is refused", NFCError.Refused, function() { nfc_pages_write(tag, 40, [1, 2, 3, 4], cb()); });
        ask(_s + "page 2 is refused", NFCError.Refused, function() { nfc_pages_write(tag, 2, [0, 0, 255, 255], cb()); });
        ask(_s + "half a page is refused", NFCError.InvalidArgument, function() { nfc_pages_write(tag, 5, [1, 2], cb()); });
        ask(_s + "pages that don't exist", NFCError.InvalidArgument, function() { nfc_pages_read(tag, 230, 2, cb()); });
        ask(_s + "pages past the end of this tag", NFCError.Protected, function() { nfc_pages_read(tag, 44, 4, cb()); });
        ask(_s + "read-only without the words", NFCError.NotConfirmed, function() { nfc_make_read_only(tag, "yes", cb()); }, function(_r, _n) { check(_n + ": nothing was locked", tag.writable && sim.mem[10] == 0 && sim.mem[15] == 0); });
        ask(_s + "write before the lock", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("for ever"), cb()); });
        ask(_s + "read-only for ever", NFCError.Ok, function() { nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, cb()); }, function(_r, _n)
        {
            check(_n + ": the tag struct says so", !tag.writable && !tag.can_make_read_only);
            var _open = 0;
            for (var _p = 3; _p <= 40; _p++) if (!__nfc_sim_locked(sim, _p) && _p < 40) _open += 1;
            equal(_n + ": every page is closed", _open, 0);
        });
        ask(_s + "write after the lock", NFCError.ReadOnly, function() { nfc_ndef_write(tag, nfc_record_text("no"), cb()); });
        ask(_s + "pages after the lock", NFCError.ReadOnly, function() { nfc_pages_write(tag, 4, [0, 0, 0, 0], cb()); });
        ask(_s + "reading still works", NFCError.Ok, function() { nfc_ndef_read(tag, cb()); }, function(_r, _n) { equal(_n, _r.records[0].text, "for ever"); });
        away(_style);
        ask(_s + "read a tag that is gone", NFCError.TagLost, function() { nfc_ndef_read(tag, cb()); });
        ask(_s + "write to no tag", NFCError.InvalidArgument, function() { nfc_ndef_write({ a: 1 }, [], cb()); });
        event(_s + "the locked tag again", NFCEvent.TagFound, function() { tap_again(); }, function(_e, _n) { check(_n + ": read-only", !tag.writable && tag.records[0].text == "for ever"); });

        // the next tag comes without the first one going away
        event(_s + "another tag: the old one is lost", NFCEvent.TagLost, function() { sim = nfc_simulator_tag("NTAG216", { bytes: nfc_ndef_encode(message_of(868)) }); tap_again(); });
        event(_s + "another tag: found", NFCEvent.TagFound, function() { }, function(_e, _n) { equal(_n + ": a full NTAG216", $"{array_length(tag.bytes)} {tag.capacity} {tag.last_page}", "868 868 221"); });
        ask(_s + "write 868 bytes", NFCError.Ok, function() { nfc_ndef_write(tag, message_of(868), cb()); }, function(_r, _n) { check(_n, _r.verified); add_sum(sim.mem); });
        away(_style);
        tap(_s + "a full NTAG215", "NTAG215", { bytes: nfc_ndef_encode(message_of(492)), uid: "08aabbcc" }, function(_e, _n)
        {
            equal(_n, $"{array_length(tag.bytes)} {tag.capacity} {tag.last_page}", "492 492 127");
            check(_n + ": its id changes every time, and that is told", tag.uid_is_random);
        });
        // around 255 bytes the length takes three bytes instead of one
        for (var _i = 252; _i <= 258; _i++) sized(_s, _i);
        away(_style);
        tap(_s + "a small Ultralight", "ULTRALIGHT", { records: [nfc_record_text("a")] }, function(_e, _n) { equal(_n, $"{tag.capacity} {tag.last_page} {tag.records[0].text}", "46 15 a"); });
        away(_style);
        tap(_s + "a tag that is no NDEF tag", "OTHER", {}, function(_e, _n) { check(_n, !tag.has_ndef && !tag.is_blank && !tag.has_pages && tag.ndef_error == NFCError.NotFormatted && tag.uid != ""); });
        ask(_s + "write to it", NFCError.NotFormatted, function() { nfc_ndef_write(tag, nfc_record_text("a"), cb(), { format: true }); });
        ask(_s + "its pages", NFCError.Unsupported, function() { nfc_pages_read(tag, 0, 4, cb()); });
        away(_style);
        tap(_s + "a blank tag", "ULTRALIGHT", { blank: true }, function(_e, _n) { check(_n, tag.is_blank && !tag.has_ndef && tag.writable && tag.ndef_error == NFCError.NotFormatted); });
        ask(_s + "a blank tag is not prepared without asking", NFCError.NotFormatted, function() { nfc_ndef_write(tag, nfc_record_text("a"), cb()); }, function(_r, _n) { equal(_n, sim.mem[12], 0); });
        ask(_s + "a blank tag can't be locked", NFCError.NotFormatted, function() { nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, cb()); });
        ask(_s + "prepare a blank tag", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("new"), cb(), { format: true }); }, function(_r, _n) { equal(_n, $"{nfc_simulator_look(sim).records[0].text} {tag.has_ndef} {tag.is_blank}", $"new {true} {false}"); });
        away(_style);
        tap(_s + "a damaged tag", "NTAG213", { damaged: true }, function(_e, _n) { equal(_n, tag.ndef_error, NFCError.Damaged); });
        ask(_s + "writing repairs it", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("well"), cb()); }, function(_r, _n) { equal(_n, nfc_simulator_look(sim).records[0].text, "well"); });
        away(_style);
        tap(_s + "a good block with a broken message", "NTAG213", { damaged: [3, 4, 0xD1, 9, 9, 9, 0xFE] }, function(_e, _n) { check(_n, tag.ndef_error == NFCError.Damaged && array_length(tag.bytes) == 4 && array_length(tag.records) == 0); });
        away(_style);
        tap(_s + "a tag with a password", "NTAG213", { password: true }, function(_e, _n) { equal(_n, tag.ndef_error, NFCError.Protected); });
        ask(_s + "write to it", NFCError.Protected, function() { nfc_ndef_write(tag, nfc_record_text("a"), cb()); });
        away(_style);
        tap(_s + "a tag that forgets a page", "NTAG213", { wrong_write: true });
        ask(_s + "reading back notices it", NFCError.VerifyFailed, function() { nfc_ndef_write(tag, nfc_record_text("0123456789012345678901234567890123456789"), cb()); }, function(_r, _n) { check(_n, !_r.verified); });
        ask(_s + "once more", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("0123456789012345678901234567890123456789"), cb()); });
        away(_style);
        refused_cards(_style);
        // switched off
        event(_s + "NFC is switched off", NFCEvent.StateChanged, function() { nfc_simulator_set_enabled(false); }, function(_e, _n) { check(_n, !_e.enabled && nfc_can_scan() == NFCError.Off && !nfc_simulator_tap(sim)); });
        event(_s + "the reader is unplugged", NFCEvent.StateChanged, function() { nfc_simulator_set_enabled(true, false); }, function(_e, _n) { check(_n, !_e.enabled && nfc_can_scan() == NFCError.NoReader); });
        event(_s + "and back again", NFCEvent.StateChanged, function() { nfc_simulator_set_enabled(true); }, function(_e, _n) { check(_n, _e.enabled && nfc_can_scan() == NFCError.Ok); });
        // the scan ends in the middle of a request
        tap(_s + "a tag before the end", "NTAG213", {});
        ask(_s + "a request when the scan stops", NFCError.Cancelled, function() { nfc_ndef_read(tag, cb()); nfc_scan_stop(); }, function(_r, _n) { check(_n, !nfc_is_scanning() && is_undefined(nfc_get_tag()) && !tag.present); });
        event(_s + "the end is told", NFCEvent.ScanStopped, function() { });
        ask(_s + "a request without a scan", NFCError.NotScanning, function() { nfc_ndef_read(tag, cb()); });
        act("", function() { scan(); });
        quiet(_s + "the new scan hears nothing of the old one", function() { });
    };

    static sized = function(_s, _size)
    {
        var _me = self;
        array_push(steps, { name: $"{_s}write {_size} bytes", wait: "answer", type: NFCError.Ok, after: method(self, function(_r, _n) { check(_n + ": read back", _r.verified && __nfc_same_bytes(nfc_simulator_look(sim).bytes, _r.bytes)); add_sum(sim.mem); }),
            run: method({ t: _me, n: _size }, function() { nfc_ndef_write(t.tag, t.message_of(n), t.cb()); }) });
    };

    static refused_cards = function(_style)
    {
        var _kinds = ["BANK CARD", "PASSPORT", "TRANSPORT CARD"];
        for (var _i = 0; _i < 3; _i++)
        {
            var _me = self;
            array_push(steps, { name: $"[{_style}] {string_lower(_kinds[_i])}: refused", wait: "event", type: NFCEvent.TagRefused, run: method({ t: _me, k: _kinds[_i] }, function() { nfc_simulator_tap(nfc_simulator_tag(k)); }),
                after: method(self, function(_e, _n) { check(_n + ", and its id is not told", _e.error == NFCError.Refused && is_undefined(_e.tag) && is_undefined(nfc_get_tag()));
                    check(_n + ", only the kinds of its chip", string_pos("Iso", _e.techs) + string_pos("Mifare", _e.techs) > 0 && string_pos("04", _e.techs) == 0, _e.techs); }) });
        }
    };

    /// The tag is pulled away after each possible number of written pages. What stays on it must be the old message or
    /// nothing, never something broken, and the next try must work.
    /// A pretend phone shows the game's message to another pretend phone
    static share = function()
    {
        act("[share]", function()
        {
            nfc_simulator_start("phone");
            check("[share] a phone can share", nfc_get_info().can_share);
            equal("[share] too big", nfc_share_start(nfc_record_text(string_repeat("a", 1100)), method(self, on_event)), NFCError.TooBig);
            check("[share] and nothing is shown", !nfc_is_sharing() && is_undefined(nfc_simulator_read_share()));
            equal("[share] start", nfc_share_start([nfc_record_data(NFC_TEST_TYPE, { hp: 5 }), nfc_record_text("hola")], method(self, on_event)), NFCError.Ok);
            check("[share] it is shown", nfc_is_sharing());
            equal("[share] a second start is busy", nfc_share_start(nfc_record_text("x"), method(self, on_event)), NFCError.Busy);
            equal("[share] no scan while it is shown", nfc_scan_start(method(self, on_event)), NFCError.Busy);
        });
        event("[share] another phone reads it", NFCEvent.ShareRead, function()
        {
            var _r = nfc_simulator_read_share();
            equal("[share] the data", nfc_record_get_json(_r.records[0]).hp, 5);
            equal("[share] the text", _r.records[1].text, "hola");
        });
        event("[share] stop", NFCEvent.ShareStopped, function() { nfc_share_stop(); }, function(_e, _n)
        {
            equal(_n, _e.error, NFCError.Ok);
            check(_n + ": nothing is shown any more", !nfc_is_sharing() && is_undefined(nfc_simulator_read_share()));
            nfc_simulator_start("reader");
            equal("[share] a USB reader can't", nfc_share_start(nfc_record_text("x"), method(self, on_event)), NFCError.Unsupported);
            nfc_simulator_stop();
        });
    };

    static pulled_away = function()
    {
        for (var _i = 0; _i <= 12; _i++) // this message needs 13 pages
        {
            var _me = self;
            var _s = $"[reader] pulled away after {_i} pages";
            array_push(steps, { name: _s, wait: "event", type: NFCEvent.TagFound, after: undefined, run: method({ t: _me, n: _i }, function()
            {
                t.sim = nfc_simulator_tag("NTAG213", { records: [nfc_record_text("the old message, long enough")], break_after: n });
                t.tap_again();
            }) });
            ask(_s + ": the write says so", NFCError.TagLost, function() { nfc_ndef_write(tag, nfc_record_text("a new message, which is a bit longer"), cb()); }, function(_r, _n)
            {
                var _l = nfc_simulator_look(sim);
                var _text = (array_length(_l.records) > 0) ? _l.records[0].text : "";
                check(_n + ", and nothing broken is left", _l.error == NFCError.Ok && (_text == "" || _text == "the old message, long enough"), $"{nfc_error_name(_l.error)} '{_text}'");
            });
            event(_s + ": told as lost", NFCEvent.TagLost, function() { });
            event(_s + ": held there again", NFCEvent.TagFound, function() { tap_again(); });
            ask(_s + ": the second try works", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("a new message, which is a bit longer"), cb()); }, function(_r, _n)
            {
                equal(_n, nfc_simulator_look(sim).records[0].text, "a new message, which is a bit longer");
            });
            away("reader");
        }
    };

    static reader_only = function()
    {
        tap("[reader] a lock that breaks off", "NTAG213", { records: [nfc_record_text("x")], break_after: 1 });
        ask("[reader] the lock says that it is not complete", NFCError.TagLost, function() { nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, cb()); }, function(_r, _n) { check(_n, string_pos("locked already", _r.message) > 0, _r.message); });
        event("[reader] the tag is gone", NFCEvent.TagLost, function() { });
        event("[reader] the half-locked tag again", NFCEvent.TagFound, function() { tap_again(); }, function(_e, _n) { check(_n + ": still readable", tag.records[0].text == "x"); });
        ask("[reader] finish the lock", NFCError.Ok, function() { nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, cb()); }, function(_r, _n) { check(_n, _r.verified && __nfc_sim_locked(sim, 4) && __nfc_sim_locked(sim, 39) && __nfc_sim_locked(sim, 16)); });
        away("reader");
        // found, but gone before it was read: first found, then lost
        event("[reader] a tag that only flies by", NFCEvent.TagFound, function() { sim = nfc_simulator_tag("NTAG213", { records: [nfc_record_text("x")] }); tap_again(); nfc_simulator_take_away(); }, function(_e, _n) { equal(_n, tag.ndef_error, NFCError.TagLost); });
        event("[reader] and is lost", NFCEvent.TagLost, function() { });
        // the block that the maker puts before the message stays
        tap("[reader] a tag with the maker's block", "NTAG213", {});
        ask("[reader] write behind it", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("x"), cb()); }, function(_r, _n) { equal(_n, nfc_bytes_to_hex([sim.mem[16], sim.mem[17], sim.mem[18], sim.mem[19], sim.mem[20], sim.mem[21]]), "0103a00c3403"); });
        away("reader");
    };

    static browser_only = function()
    {
        tap("[browser] a tag", "NTAG213", { records: [nfc_record_text("web")] }, function(_e, _n) { equal(_n, $"{tag.records[0].text} {tag.capacity}", "web 0"); });
        ask("[browser] reading again", NFCError.Unsupported, function() { nfc_ndef_read(tag, cb()); });
        ask("[browser] writing can't be compared", NFCError.Ok, function() { nfc_ndef_write(tag, nfc_record_text("new"), cb()); }, function(_r, _n) { check(_n, !_r.verified && _r.success && tag.records[0].text == "new" && nfc_simulator_look(sim).records[0].text == "new"); });
        ask("[browser] too big", NFCError.TooBig, function() { nfc_ndef_write(tag, message_of(500), cb()); });
        ask("[browser] pages", NFCError.Unsupported, function() { nfc_pages_read(tag, 0, 4, cb()); });
        ask("[browser] read-only", NFCError.Ok, function() { nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, cb()); });
        refused_browser();
    };
    static refused_browser = function()
    {
        event("[browser] the next tag: the old one is lost", NFCEvent.TagLost, function() { sim = nfc_simulator_tag("NTAG213", { damaged: true }); tap_again(); });
        event("[browser] a damaged tag", NFCEvent.TagFound, function() { }, function(_e, _n) { equal(_n, tag.ndef_error, NFCError.Damaged); });
    };

    static once = function()
    {
        act("", function() { nfc_simulator_start("phone"); equal("[phone] a scan for one tag", nfc_scan_start(method(self, on_event), { once: true, message: "Hold it", sound: false, presence_ms: 100 }), NFCError.Ok); });
        tap("[phone] the one tag", "NTAG213", { records: [nfc_record_text("one")] });
        event("[phone] the scan ends by itself", NFCEvent.ScanStopped, function() { }, function(_e, _n)
        {
            check(_n, !nfc_is_scanning() && _e.error == NFCError.Ok && tag.records[0].text == "one");
            check("[phone] a tap after the end", !nfc_simulator_tap(sim));
            nfc_simulator_set_enabled(false);
            equal("[phone] no scan while NFC is off", nfc_scan_start(method(self, on_event)), NFCError.Off);
            nfc_simulator_stop();
        });
        quiet("[phone] and nothing more comes", function() { });
    };

    // --------------------------------------------------------------------------------------------------- [real], [card]

    static real_device = function()
    {
        var _i = nfc_get_info();
        note($"this device: supported {_i.supported}, reader {_i.has_reader}, on {_i.enabled}, {_i.backend}, readers {_i.readers}, \"{_i.message}\"");
        check("[real] the answers fit together", !_i.simulated && (_i.supported || !_i.enabled) && (_i.has_reader || !_i.enabled) && is_array(_i.readers) && (_i.enabled || _i.message != ""));
        var _want = !_i.supported ? NFCError.Unsupported : (!_i.has_reader ? NFCError.NoReader : (_i.enabled ? NFCError.Ok : NFCError.Off));
        equal("[real] nfc_can_scan", nfc_can_scan(), _want);
        nfc_launch_listen(method(self, function(_t) { note($"the game was started by a tag: {_t.uid} {array_length(_t.records)} records, first: {(array_length(_t.records) > 0) ? _t.records[0].type_name + " " + _t.records[0].text : "none"}"); }));
        if (os_type != os_android) check("[real] no settings page here", !nfc_open_settings());
        if (!_i.can_share)
        {
            var _sh = nfc_share_start(nfc_record_text("x"), method(self, on_event));
            check("[real] no sharing where it can't", _sh != NFCError.Ok && !nfc_is_sharing(), nfc_error_name(_sh));
        }
        if (_want != NFCError.Ok)
        {
            quiet("[real] a scan that can't start is silent", function() { equal("[real] and says why", nfc_scan_start(method(self, on_event)), nfc_can_scan()); check("[real] nothing runs", !nfc_is_scanning()); });
            return;
        }
        if (_i.shows_sheet || _i.needs_press) return; // a sheet of the system would wait for a person
        if (with_card) return; // a tag lies there already: real_card() scans
        repeat (2)
        {
            quiet("[real] a scan starts and waits", function() { equal("[real] start", nfc_scan_start(method(self, on_event)), NFCError.Ok); });
            event("[real] and stops", NFCEvent.ScanStopped, function() { nfc_scan_stop(); }, function(_e, _n) { equal(_n, _e.error, NFCError.Ok); });
        }
    };

    static real_card = function()
    {
        event("[card] the tag is found", NFCEvent.TagFound, function() { equal("[card] the scan starts", nfc_scan_start(method(self, on_event)), NFCError.Ok); }, function(_e, _n)
        {
            note($"the tag: {tag.uid} {tag.kind_name}, room {tag.capacity}, pages {tag.has_pages}, last page {tag.last_page}, {array_length(tag.records)} records {nfc_error_name(tag.ndef_error)}");
            check(_n + ": it has an id and can be written", tag.uid != "" && tag.writable && !tag.simulated);
        });
        ask("[card] write", NFCError.Ok, function() { nfc_ndef_write(tag, [nfc_record_data(NFC_TEST_TYPE, { hp: 9 }), nfc_record_text("Ñandú 😀"), nfc_record_uri("https://kaguva.com")], cb(), { format: true }); }, function(_r, _n)
        {
            equal(_n + ": read back when the platform can", _r.verified, nfc_get_info().can_verify);
            equal(_n + ": content", nfc_record_get_json(tag.records[0]).hp, 9);
        });
        if (nfc_get_info().can_use_pages)
        {
            ask("[card] read again", NFCError.Ok, function() { nfc_ndef_read(tag, cb()); }, function(_r, _n) { equal(_n, _r.records[2].uri, "https://kaguva.com"); });
            ask("[card] read pages", NFCError.Ok, function() { nfc_pages_read(tag, 0, 4, cb()); }, function(_r, _n) { equal(_n, _r.bytes[12], 0xE1); });
            ask("[card] write pages", NFCError.Ok, function() { nfc_pages_write(tag, tag.last_page - 1, [1, 2, 3, 4, 5, 6, 7, 8], cb()); }, function(_r, _n) { check(_n, _r.verified); });
            ask("[card] pages past the end", NFCError.Protected, function() { nfc_pages_read(tag, 200, 4, cb()); });
            ask("[card] still there after a refusal", NFCError.Ok, function() { nfc_ndef_read(tag, cb()); });
            ask("[card] fill it", NFCError.Ok, function() { nfc_ndef_write(tag, message_of(tag.capacity), cb()); }, function(_r, _n) { check(_n, _r.verified); });
        }
        ask("[card] read-only for ever", NFCError.Ok, function() { nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, cb()); });
        ask("[card] write after the lock", NFCError.ReadOnly, function() { nfc_ndef_write(tag, [], cb()); });
        event("[card] the scan ends", NFCEvent.ScanStopped, function() { nfc_scan_stop(); });
    };

    // --------------------------------------------------------------------------------------------------------- the order

    formats();
    wrong_use();
    fuzz();
    real_device();
    if (_card) real_card();
    var _styles = ["reader", "phone"];
    for (var _i = 0; _i < 2; _i++)
    {
        open(_styles[_i]);
        both(_styles[_i]);
        close(_styles[_i]);
    }
    open("reader");
    pulled_away();
    reader_only();
    close("reader");
    open("browser");
    browser_only();
    close("browser");
    once();
    share();
    act("", function() { note($"checksum {sum} (the same on every platform)"); equal("the checksum of every platform", sum, NFC_TEST_SUM); });
}
#macro NFC_TEST_SUM 18224
