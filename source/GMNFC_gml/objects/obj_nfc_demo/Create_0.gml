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
/// After the self-test, on a real reader: what a card or tag says it is. Its id is never logged, nothing is written,
/// and a refused card (payments, identity, doors, travel) gives only the names of its chip's kinds.
discover_event = function(_e)
{
    switch (_e.type)
    {
        case NFCEvent.TagRefused:
            discover_seen += 1;
            log_line($"DISCOVER refused card, kinds: {_e.techs}");
            say($"A card was refused, as it should be. Its kinds: {_e.techs}");
            break;
        case NFCEvent.TagFound:
            discover_seen += 1;
            var _t = _e.tag;
            log_line($"DISCOVER tag: {_t.kind_name}, NDEF {_t.has_ndef}, {array_length(_t.records)} records, room {_t.capacity}, writable {_t.writable}, pages {_t.has_pages}");
            say($"Found a tag: {_t.kind_name}. Nothing is written.");
            break;
        case NFCEvent.TagLost: log_line("DISCOVER taken away"); break;
        case NFCEvent.ScanStopped: log_line($"DISCOVER the scan ended: {_e.error_name} {_e.message}"); break;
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
}
else if (nfc_can_scan() != NFCError.Ok) set_pretend(true); // nothing to scan with: play with pretend tags
