var _web = os_browser != browser_not_a_browser;
var _ww = max(1, _web ? browser_width : window_get_width());
var _wh = max(1, _web ? browser_height - 5 : window_get_height()); // 5: the page leaves a line under the canvas
if (_web && (window_get_width() != _ww || window_get_height() != _wh)) window_set_size(_ww, _wh);
var _phone = !_web && (os_type == os_android || os_type == os_ios);
if (_phone) // the window's size is not the screen's there; the demo is always sideways
{
    _ww = max(display_get_width(), display_get_height());
    _wh = min(display_get_width(), display_get_height());
}
var _w = clamp(DEMO_H * _ww / _wh, 1180, 1700);
if (_phone) display_set_gui_maximise(_wh / DEMO_H, _wh / DEMO_H, 0, 0); // the whole screen
else display_set_gui_size(_w, DEMO_H);
draw_clear(DEMO_BACK);
var _edge = _phone ? 62 : 20; // phones: keep clear of the camera and the round corners
var _sim = nfc_simulator_is_running();
var _scanning = nfc_is_scanning();
var _free = !asking && (is_undefined(tests) || shot > 0);
var _on = _free && !busy && !is_undefined(tag);

// ------------------------------------------------------------------------------------------------ left: the creature
var _x = _edge;
var _lw = floor((_w - _edge * 2 - 20) * 0.5);
demo_text(_x, 14, "GMNFC", 32);
demo_text(_x + 118, 24, _sim ? "Pretend reader: no real tags" : (info.backend + (info.enabled ? "" : ": " + info.message)), 20, _sim ? DEMO_BAD : DEMO_SOFT, fa_left, _lw - 118);
demo_card(_x, 60, _lw, 330);
if (is_undefined(creature))
{
    demo_text(_x + _lw / 2, 150, is_undefined(tag) ? (_scanning ? "Hold a tag there" : "Nobody is here") : "No creature lives on this tag", 28, DEMO_SOFT, fa_center, _lw - 40);
    if (demo_button(_x + _lw / 2 - 150, 220, 300, 60, "Put a creature on it", _on && tag.writable))
        save_creature({ nick: names[irandom(array_length(names) - 1)], level: 1, hue: irandom(255) }, "A creature moved in");
}
else
{
    demo_creature(_x + 170, 235, 105, creature.hue, creature.level, !is_undefined(tag));
    var _tx = _x + 320;
    demo_text(_tx, 90, creature.nick, 40, DEMO_TEXT, fa_left, _lw - 340);
    demo_text(_tx, 140, $"Level {creature.level}", 28, DEMO_GOOD);
    demo_text_wrapped(_tx, 182, "It lives on the tag: take the figure to a friend's phone and it is there too.", 19, DEMO_SOFT, _lw - 340);
    if (demo_button(_tx, 300, _lw - 340, 60, "Feed: level up", _on && tag.writable && creature.level < 99))
        save_creature({ nick: creature.nick, level: creature.level + 1, hue: creature.hue }, $"{creature.nick} is now level {creature.level + 1}");
}
if (demo_button(_x, 402, _lw, 56, _scanning ? "Stop the scan" : "Scan", _free && !busy, !_scanning)) { if (_scanning) nfc_scan_stop(); else start_scan(); }
demo_card(_x, 470, _lw, 108);
demo_text_wrapped(_x + 18, 482, string_copy(message, 1, 230), 20, message_good ? DEMO_TEXT : DEMO_BAD, _lw - 36);

// ------------------------------------------------------------------------------------------------- right: the tag itself
var _rx = _x + _lw + 20;
var _rw = _w - _edge - _rx;
demo_card(_rx, 14, _rw, 376);
if (is_undefined(tag)) demo_text(_rx + 18, 26, "No tag", 24, DEMO_SOFT);
else
{
    demo_text(_rx + 18, 26, tag.kind_name, 24, DEMO_TEXT, fa_left, _rw - 36);
    demo_text(_rx + 18, 58, $"Id {tag.uid}. Anyone can copy an id: it proves nothing.", 18, DEMO_SOFT, fa_left, _rw - 36);
    demo_text(_rx + 18, 84, $"{array_length(tag.bytes)} bytes used" + ((tag.capacity > 0) ? $" of {tag.capacity}" : "") + (tag.writable ? "" : ". Read-only"), 18, DEMO_SOFT, fa_left, _rw - 36);
    var _link = "";
    for (var _i = 0; _i < min(4, array_length(tag.records)); _i++)
    {
        var _r = tag.records[_i];
        var _y = 122 + _i * 52;
        var _what = (_r.kind == "poster") ? _r.title + "  " + _r.uri : ((_r.uri != "") ? _r.uri : _r.text);
        demo_text(_rx + 18, _y, _r.kind + ((_r.kind == "data" || _r.kind == "mime") ? " " + _r.type_name : ""), 16, DEMO_BLUE, fa_left, _rw - 36);
        demo_text(_rx + 18, _y + 20, string_replace_all(string_copy(_what, 1, 80), "\n", " "), 20, DEMO_TEXT, fa_left, _rw - 36);
        if (_link == "" && nfc_uri_is_web(_r.uri)) _link = _r.uri;
    }
    if (_link != "" && demo_button(_rx + 18, 334, _rw - 36, 44, "Open " + _link, _free, false)) url_open(_link); // never without a press
}
var _bw = (_rw - 20) / 3;
if (demo_button(_rx, 402, _bw, 56, "Write a text", _on && tag.writable)) write(nfc_record_text("Hello from GameMaker!"), "The text is on the tag");
if (demo_button(_rx + _bw + 10, 402, _bw, 56, "Write a link", _on && tag.writable)) write([nfc_record_uri("https://kaguva.com"), nfc_record_text("Free games")], "The link is on the tag");
if (demo_button(_rx + (_bw + 10) * 2, 402, _bw, 56, "Empty it", _on && tag.writable, false)) write([], "The tag is empty");
var _hw = (_rw - 10) / 2;
if (demo_button(_rx, 470, _hw, 48, "Make read-only...", _on && tag.can_make_read_only, false)) asking = true;
if (demo_button(_rx + _hw + 10, 470, _hw, 48, "NFC settings", _free && _phone && os_type == os_android && !_sim, false)) nfc_open_settings();
if (demo_button(_rx, 530, _rw, 48, _sim ? "End the pretend reader" : "Start the pretend reader", _free && !busy, false)) set_pretend(!_sim);

// ------------------------------------------------------------------------------------------------ below: pretend tags
if (_sim)
{
    var _n = array_length(pretend);
    var _pw = (_w - _edge * 2 - 10 * _n) / (_n + 1);
    demo_text(_x, 592, "Hold a pretend tag there:", 18, DEMO_SOFT);
    for (var _i = 0; _i < _n; _i++) if (demo_button(_x + _i * (_pw + 10), 620, _pw, 56, pretend[_i][0], _free && !busy && _scanning, false)) nfc_simulator_tap(pretend[_i][1]);
    if (demo_button(_x + _n * (_pw + 10), 620, _pw, 56, "Take away", _on)) nfc_simulator_take_away();
}
if (!is_undefined(tests) && shot == 0) demo_text(_w / 2, 688, "self-test running", 18, DEMO_SOFT, fa_center);

// -------------------------------------------------------------------------------------------------- the clear warning
if (!asking) exit;
draw_set_alpha(0.55);
draw_set_colour(c_black);
draw_rectangle(0, 0, _w, DEMO_H, false);
draw_set_alpha(1);
var _bx = _w / 2 - 360;
demo_card(_bx, 190, 720, 320);
demo_text(_bx + 30, 214, "Lock this tag for ever?", 34, DEMO_BAD);
demo_text_wrapped(_bx + 30, 272, nfc_read_only_warning(), 24, DEMO_TEXT, 660);
if (demo_button(_bx + 30, 420, 320, 64, "No, keep it open", true)) asking = false;
if (demo_button(_bx + 370, 420, 320, 64, "Yes, lock it for ever", true, false))
{
    asking = false;
    busy = true;
    nfc_make_read_only(tag, NFC_CONFIRM_PERMANENT, function(_r) { busy = false; say(_r.success ? "The tag is read-only now, for ever." : $"Not locked: {_r.message}", _r.success); });
}
