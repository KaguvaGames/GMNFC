if (keyboard_check_pressed(vk_escape) && os_browser == browser_not_a_browser) game_end();
info_timer += 1;
if (info_timer >= 60) { info_timer = 0; info = nfc_get_info(); }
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
        var _failed = tests.failed();
        var _total = array_length(tests.list);
        log_line($"checks: {_total - _failed} passed, {_failed} failed, {_total} total");
        log_line((_failed == 0) ? "done RESULT=PASS" : "done RESULT=FAIL");
        asking = false;
        say($"Self-test: {_total - _failed} passed, {_failed} failed", _failed == 0);
        shot = 4;
        shot_timer = 0;
        break;
    case 4:
        if (shot_timer < 10) break;
        if (os_type != os_android && os_browser == browser_not_a_browser) game_end();
        tests = undefined;
        break;
}
