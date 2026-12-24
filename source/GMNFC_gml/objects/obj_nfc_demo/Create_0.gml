/// The demo of GMNFC: a creature that lives on the tag of a figure or card, and tools to read, write and lock tags. Also the
/// self-test (-autotest, GMNFC_AUTOTEST=1, or ?autotest=1 in the browser)

#macro CREATURE_TYPE "kaguva.com:creature" // use your own domain in your game

tag = undefined;       // the tag that is there now
creature = undefined;  // what the tag told: { nick, level, hue }
message = "Press Scan, then hold a tag to the phone or reader.";
message_good = true;
busy = false;          // a request runs
asking = false;        // the warning before the lock is open
info = nfc_get_info();
info_timer = 0;
names = ["Momo", "Pip", "Zuzu", "Bolt", "Nori", "Tiko"];

say = function(_text, _good = true) { message = _text; message_good = _good; };

/// The creature on a tag, or undefined. Anyone can write a tag: every value is checked before the game uses it
load_creature = function(_tag)
{
    var _r = nfc_records_find(_tag.records, "data", CREATURE_TYPE);
    var _j = is_undefined(_r) ? undefined : nfc_record_get_json(_r);
    if (!is_struct(_j)) return undefined;
    var _nick = _j[$ "nick"];
    var _level = _j[$ "level"];
    var _hue = _j[$ "hue"];
    if (!is_string(_nick) || !is_real(_level) || !is_real(_hue)) return undefined;
    return { nick: string_copy(_nick, 1, 12), level: clamp(floor(_level), 1, 99), hue: clamp(floor(_hue), 0, 255) };
};

/// Writes and says how it went
write = function(_records, _what)
{
    busy = true;
    what = _what;
    nfc_ndef_write(tag, _records, function(_r)
    {
        busy = false;
        if (_r.success) say(what + (_r.verified ? ". Read back: it is right." : "."));
        else say($"Not written: {_r.message}", false);
        if (!is_undefined(tag)) creature = load_creature(tag);
    }, { format: true });
};

save_creature = function(_c, _what)
{
    write([nfc_record_data(CREATURE_TYPE, _c), nfc_record_uri("https://kaguva.com")], _what); // the link is for phones without the game
};

on_event = function(_e)
{
    switch (_e.type)
    {
        case NFCEvent.TagFound:
            tag = _e.tag;
            asking = false;
            creature = load_creature(tag);
            if (tag.ndef_error != NFCError.Ok) say($"{nfc_error_name(tag.ndef_error)}: {tag.ndef_message}", false);
            else if (!is_undefined(creature)) say($"{creature.nick} wakes up!");
            else say($"A tag with {array_length(tag.records)} record{(array_length(tag.records) == 1) ? "" : "s"}.");
            break;
        case NFCEvent.TagLost: tag = undefined; asking = false; busy = false; say("The tag is gone."); break;
        case NFCEvent.TagRefused: say(_e.message, false); break;
        case NFCEvent.StateChanged: say(_e.message, _e.enabled); break;
        case NFCEvent.ScanStopped:
            tag = undefined; asking = false; busy = false;
            say((_e.error == NFCError.Ok) ? "The scan has stopped." : $"The scan ended: {_e.error_name}. {_e.message}", _e.error == NFCError.Ok);
            break;
    }
    info = nfc_get_info();
};

start_scan = function()
{
    var _error = nfc_scan_start(on_event, { message: "Hold your figure near the top of the phone" });
    if (_error == NFCError.Ok) say("Scanning: hold a tag there.");
    else say($"The scan did not start: {nfc_error_name(_error)}. {nfc_get_info().message}", false);
};

// tags for the pretend reader
make_pretend = function()
{
    pretend = [
        ["Figure", nfc_simulator_tag("NTAG215", { records: [nfc_record_data(CREATURE_TYPE, { nick: "Momo", level: 4, hue: 140 }), nfc_record_uri("https://kaguva.com")] })],
        ["Poster", nfc_simulator_tag("NTAG213", { records: [nfc_record_poster("https://kaguva.com", "Play our games")], read_only: true })],
        ["New card", nfc_simulator_tag("NTAG213")],
        ["Blank chip", nfc_simulator_tag("ULTRALIGHT", { blank: true })],
        ["Damaged", nfc_simulator_tag("NTAG213", { damaged: true })],
        ["Bank card", nfc_simulator_tag("BANK CARD")]];
};
set_pretend = function(_on)
{
    nfc_scan_stop();
    if (_on) { nfc_simulator_start(); make_pretend(); start_scan(); }
    else nfc_simulator_stop();
    info = nfc_get_info();
};
pretend = [];

// Android: a tag can start the game, when the extension option for it is on
nfc_launch_listen(function(_tag)
{
    show_debug_message($"GMNFC demo: started by a tag, {nfc_bytes_to_text(_tag.records[0].payload)}");
    creature = load_creature(_tag);
    say(is_undefined(creature) ? "A tag started the game." : $"{creature.nick} started the game! Press Scan to play with it.");
});

// -------------------------------------------------------------------------------------------------------- the self-test
var _word = environment_get_variable("GMNFC_AUTOTEST");
autotest = DEMO_AUTOTEST || _word != "";
for (var _i = 0; _i <= parameter_count(); _i++)
{
    var _p = string(parameter_string(_i));
    if (string_pos("autotest", _p) > 0) { autotest = true; _word += _p; }
}
tests = undefined;
discover = false;
discover_seen = 0;
discover_refused = 0;
discover_again = false;
/// The time of day, for logs that two phones write at once
clock = function()
{
    var _p = function(_n) { return (_n < 10) ? "0" + string(_n) : string(_n); };
    return $"{_p(current_hour)}:{_p(current_minute)}:{_p(current_second)}";
};
/// After the self-test, on a real reader: what a card or tag says it is. Its id is never logged, nothing is written,
/// and a refused card (payments, identity, doors, travel) gives only the names of its chip's kinds.
discover_event = function(_e)
{
    switch (_e.type)
    {
        case NFCEvent.TagRefused:
            discover_refused += 1; // in the two-phone test another card (such as the phone's wallet) may answer first: keep looking
            log_line($"DISCOVER refused card, kinds: {_e.techs}");
            say($"A card was refused, as it should be. Its kinds: {_e.techs}");
            break;
        case NFCEvent.TagFound:
            discover_seen += 1;
            var _t = _e.tag;
            log_line($"DISCOVER tag: {_t.kind_name}, NDEF {_t.has_ndef}, {array_length(_t.records)} records, room {_t.capacity}, writable {_t.writable}, pages {_t.has_pages}");
            for (var _i = 0; _i < min(array_length(_t.records), 4); _i++) // what the records say (a game's data, never an id)
            {
                var _rec = _t.records[_i];
                var _what = (_rec.text != "") ? _rec.text : ((_rec.uri != "") ? _rec.uri : nfc_bytes_to_text(_rec.payload));
                log_line($"DISCOVER record {_i + 1}: {_rec.type_name}: {string_copy(_what, 1, 120)}");
            }
            say($"Found a tag: {_t.kind_name}. Nothing is written.");
            break;
        case NFCEvent.TagLost: log_line("DISCOVER taken away"); break;
        case NFCEvent.ScanStopped:
            log_line($"DISCOVER the scan ended: {_e.error_name} {_e.message}");
            discover_again = _e.error != NFCError.Cancelled; // iOS closes its sheet after 60 seconds: open it again
            break;
    }
};
/// After the self-test, on a phone that can share: shows one record of the game to another phone, which reads it
share_event = function(_e)
{
    if (_e.type == NFCEvent.ShareRead) { share_reads += 1; log_line("SHARE another phone read the message"); say("The other phone read it!"); }
    if (_e.type == NFCEvent.ShareStopped) log_line($"SHARE stopped: {_e.error_name} {_e.message}");
};
share_reads = 0;
p2p = false;
p2p_end = -1;
#macro DEMO_P2P_SECONDS 180
/// One frame of the two-phone test
p2p_step = function()
{
    p2p_timer += 1;
    var _t = p2p_timer / 60;
    switch (p2p_state)
    {
        case 0:
            log_line($"start GMNFC {nfc_get_version()} two-phone test, os {os_type}, {clock()}");
            var _i = nfc_get_info();
            var _until = $"{DEMO_P2P_SECONDS} seconds";
            if (_i.can_share)
            {
                global.__nfc_share_trace = true; // log the other phone's commands and our answers (only our own message)
                var _sh = nfc_share_start([nfc_record_data("kaguva.com:creature", { nick: "Pixie", level: 7, hue: 120 }), nfc_record_text("Hello from GMNFC")], share_event);
                log_line($"SHARE start: {nfc_error_name(_sh)}");
                if (_sh == NFCError.Ok) { say("Hold the other phone to my back now"); log_line($"SHARE ready at {clock()} for {_until}: hold the other phone to my back now"); p2p_state = 1; }
                else p2p_state = 9;
            }
            else if (nfc_can_scan() == NFCError.Ok)
            {
                discover_seen = 0; discover_refused = 0; discover_again = false;
                var _r = nfc_scan_start(discover_event, { message: "Hold this phone to the other phone's back" });
                log_line($"DISCOVER start: {nfc_error_name(_r)}");
                if (_r == NFCError.Ok) { say("Hold this phone to the other phone's back"); log_line($"DISCOVER ready at {clock()} for {_until}"); p2p_state = 2; }
                else p2p_state = 9;
            }
            else { log_line($"nothing to do here: {_i.message}"); p2p_state = 9; }
            p2p_timer = 0;
            p2p_end = -1;
            break;
        case 1: // sharing
            if (share_reads > 0 && p2p_end < 0) p2p_end = p2p_timer + 4 * 60; // 4 more seconds: it may be read twice
            if ((p2p_end < 0) ? (_t < DEMO_P2P_SECONDS) : (p2p_timer < p2p_end)) break;
            nfc_share_stop();
            log_line($"SHARE end at {clock()}: read {share_reads} times");
            p2p_state = (share_reads > 0) ? 8 : 9;
            break;
        case 2: // looking
            if (discover_again && discover_seen == 0 && _t < DEMO_P2P_SECONDS - 10)
            {
                discover_again = false;
                log_line($"DISCOVER open again at {clock()}");
                nfc_scan_start(discover_event, { message: "Hold this phone to the other phone's back" });
            }
            if (discover_seen > 0 && p2p_end < 0) p2p_end = p2p_timer + 3 * 60;
            if ((p2p_end < 0) ? (_t < DEMO_P2P_SECONDS) : (p2p_timer < p2p_end)) break;
            nfc_scan_stop();
            log_line($"DISCOVER end at {clock()}: {discover_seen} tags, {discover_refused} refused cards");
            p2p_state = (discover_seen > 0) ? 8 : 9;
            break;
        case 8: log_line("done RESULT=PASS"); p2p_state = 10; break;
        case 9: log_line("done RESULT=FAIL"); p2p_state = 10; break;
    }
};
log_name = "gmnfc_autotest_log.txt";
shot = 0;
shot_timer = 0;
log_line = function(_line)
{
    show_debug_message("[GMNFC autotest] " + _line);
    var _f = file_text_open_append(log_name);
    file_text_write_string(_f, _line);
    file_text_writeln(_f);
    file_text_close(_f);
};
window_set_caption("GMNFC demo");
if (autotest)
{
    if (file_exists(log_name)) file_delete(log_name);
    log_line($"start GMNFC {nfc_get_version()}, os {os_type}, browser {os_browser}, build type {GM_build_type}");
    // an error ends the run with a FAIL instead of a window that waits for a click
    global.nfc_log_line = log_line;
    exception_unhandled_handler(function(_e)
    {
        global.nfc_log_line("FAIL the game stopped: " + string(_e.longMessage));
        global.nfc_log_line("done RESULT=FAIL");
        return 1;
    });
    tests = new NfcTests(string_pos("card", _word) > 0);
    discover = string_pos("nodiscover", _word) == 0;
    logged = 0;
    info_logged = 0;
    // The two-phone test: no self-test. A phone that can share shows its message at once; the other looks at once
    p2p = string_pos("p2p", _word) > 0 || nfc_get_info().can_share;
    if (p2p) { tests = undefined; p2p_state = 0; p2p_timer = 0; }
}
else if (nfc_can_scan() != NFCError.Ok) set_pretend(true); // nothing to scan with: play with pretend tags
