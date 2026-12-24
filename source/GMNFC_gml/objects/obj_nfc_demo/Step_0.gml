if (keyboard_check_pressed(vk_escape) && os_browser == browser_not_a_browser) game_end();
info_timer += 1;
if (info_timer >= 60) { info_timer = 0; info = nfc_get_info(); }
if (p2p) { if (p2p_state < 10) p2p_step(); exit; }
if (is_undefined(tests)) exit;

// the self-test: log every check as it comes, then take pictures of the demo in its states
if (shot == 0)
{
    var _done = false;
    repeat (4) { _done = tests.step(); if (_done || tests.state == 1) break; }
    for (; logged < array_length(tests.list); logged++)
    {
        var _c = tests.list[logged];
        log_line((_c.pass ? "PASS " : "FAIL ") + _c.name + ((_c.detail != "") ? $"  ({_c.detail})" : ""));
    }
    for (; info_logged < array_length(tests.info); info_logged++) log_line("INFO " + tests.info[info_logged]);
    if (_done) { shot = 1; shot_timer = 0; set_pretend(true); }
    exit;
}
shot_timer += 1;
var _save = function(_name)
{
    if (os_browser != browser_not_a_browser || os_type == os_android) log_line($"SHOT {_name}"); // taken from outside
    else screen_save($"gmnfc_autotest_{_name}.png");
};
// phones need longer: the picture is taken over the network
var _wait = (os_type == os_android && os_browser == browser_not_a_browser) ? 480 : 40;
switch (shot)
{
    case 1:
        if (shot_timer == 10) nfc_simulator_tap(pretend[0][1]);
        if (shot_timer == _wait) _save("1_creature");
        if (shot_timer == _wait * 2) { nfc_simulator_tap(pretend[1][1]); shot = 2; shot_timer = 0; }
        break;
    case 2:
        if (shot_timer == _wait) _save("2_poster");
        if (shot_timer == _wait * 2) { nfc_simulator_tap(pretend[0][1]); shot = 3; shot_timer = 0; }
        break;
    case 3:
        if (shot_timer == 20) asking = true;
        if (shot_timer == _wait) _save("3_warning");
        if (shot_timer < _wait * 2) break;
        asking = false;
        set_pretend(false);
        // a phone that can show a message: another phone reads it (see share_event)
        if (discover && nfc_get_info().can_share)
        {
            say("Hold the iPhone to my back");
            log_line("SHARE hold the other phone to my back now (120 seconds)");
            share_reads = 0;
            var _sh = nfc_share_start([nfc_record_data("kaguva.com:creature", { nick: "Pixie", level: 7, hue: 120 }), nfc_record_text("Hello from GMNFC")], share_event);
            log_line($"SHARE start: {nfc_error_name(_sh)}");
            shot = (_sh == NFCError.Ok) ? 8 : 6;
        }
        // a real reader: one card held there is only looked at (see discover_event)
        else if (discover && nfc_can_scan() == NFCError.Ok)
        {
            say("Hold one card or tag to the reader now: it is only looked at, nothing is written");
            log_line("DISCOVER hold one card or tag to the reader now (120 seconds)");
            discover_again = false;
            discover_seen = 0;
            discover_refused = 0;
            var _r = nfc_scan_start(discover_event, { message: "Hold one card or tag here: it is only looked at" });
            if (_r != NFCError.Ok) { log_line($"DISCOVER the scan did not start: {nfc_error_name(_r)}"); shot = 6; }
            else shot = 5;
        }
        else shot = 6;
        shot_timer = 0;
        break;
    case 5:
        if (discover_again && discover_seen + discover_refused == 0 && shot_timer < 110 * 60)
        {
            discover_again = false;
            nfc_scan_start(discover_event, { message: "Hold one card or tag here: it is only looked at" });
        }
        if (discover_seen + discover_refused == 0 && shot_timer < 120 * 60) break;
        if (discover_seen + discover_refused > 0 && shot_timer < 3 * 60) break; // a moment for "lost"
        if (discover_seen + discover_refused == 0) log_line("DISCOVER nothing was held there");
        nfc_scan_stop();
        shot = 6;
        shot_timer = 0;
        break;
    case 8:
        if (share_reads == 0 && shot_timer < 120 * 60) break;
        if (share_reads > 0 && shot_timer < 4 * 60) break; // it may be read twice
        if (share_reads == 0) log_line("SHARE no phone read it");
        nfc_share_stop();
        shot = 6;
        shot_timer = 0;
        break;
    case 6:
        var _failed = tests.failed();
        var _total = array_length(tests.list);
        log_line($"checks: {_total - _failed} passed, {_failed} failed, {_total} total");
        log_line((_failed == 0) ? "done RESULT=PASS" : "done RESULT=FAIL");
        say($"Self-test: {_total - _failed} passed, {_failed} failed", _failed == 0);
        shot = 7;
        shot_timer = 0;
        break;
    case 7:
        if (shot_timer < 10) break;
        if (os_type != os_android && os_browser == browser_not_a_browser) game_end();
        tests = undefined;
        break;
}
