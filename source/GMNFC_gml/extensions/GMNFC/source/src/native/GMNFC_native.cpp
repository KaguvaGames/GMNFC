// Windows, macOS and Linux: the entry points that extgen declares (code_gen/native/GMNFCInternal_native.h)
#include "native/GMNFCInternal_native.h"
#include "GMNFC_native.h"
#include "nfc_reader.h"

#include <chrono>

using namespace gmnfc;

namespace
{
std::mutex g_mutex; // guards the listener: events come from the reader's thread
gm::wire::GMFunction g_listener;
std::unique_ptr<Worker> g_worker;
bool g_running = false;
std::unique_ptr<Backend> g_look; // for __nfc_sdk_info() while no scan runs
std::vector<std::string> g_readers;
std::chrono::steady_clock::time_point g_readers_until{};

void emit(const std::string& json)
{
    std::lock_guard<std::mutex> l(g_mutex);
    if (g_listener) g_listener.call(json);
}
} // namespace

std::string __nfc_sdk_info()
{
    const auto now = std::chrono::steady_clock::now();
    if (!g_look) g_look = make_backend();
    std::string why;
    const bool can = g_look->available(why);
    if (can && g_running) g_readers = g_worker->readers();
    if (can && (!g_running || g_readers.empty()) && now >= g_readers_until) {
        if (g_look->list(g_readers) != Code::Ok) g_readers.clear();
        g_readers_until = now + std::chrono::seconds(1);
    }
    const bool reader = can && !g_readers.empty();
    std::string names;
    for (const std::string& r : g_readers) names += (names.empty() ? "" : ",") + json_text(r);
    const std::string yes = reader ? "true" : "false";
    return "{\"supported\":" + std::string(can ? "true" : "false") + ",\"has_reader\":" + yes + ",\"enabled\":" + yes
        + ",\"backend\":\"PC/SC\",\"shows_sheet\":false,\"needs_press\":false,\"tells_lost\":true,\"can_use_pages\":true,\"can_make_read_only\":true,"
          "\"can_verify\":true,\"readers\":[" + names + "],\"message\":" + json_text(!can ? why : reader ? "" : "no USB reader is connected") + "}";
}

void __nfc_sdk_listen(const gm::wire::GMFunction& on_event)
{
    std::lock_guard<std::mutex> l(g_mutex);
    g_listener = on_event;
}

void __nfc_sdk_start(std::string_view, bool, std::int32_t presence_ms)
{
    if (!g_worker) g_worker = std::make_unique<Worker>(make_backend(), emit);
    g_worker->start(presence_ms);
    g_running = true;
}

void __nfc_sdk_stop(std::string_view, bool)
{
    if (g_worker) g_worker->stop();
    g_running = false;
}

void __nfc_sdk_message(std::string_view) {}

void __nfc_sdk_request(std::int32_t number, std::string_view op, std::int32_t tag, std::int32_t first, std::int32_t count, std::string_view data, bool)
{
    if (g_worker && g_running) g_worker->request(number, std::string(op), tag, first, count, std::string(data));
}

std::string __nfc_sdk_launch() { return {}; }
bool __nfc_sdk_open_settings() { return false; }

void __nfc_sdk_shutdown()
{
    __nfc_sdk_stop({}, false);
    g_worker.reset();
    g_look.reset();
    std::lock_guard<std::mutex> l(g_mutex);
    g_listener = nullptr;
}
