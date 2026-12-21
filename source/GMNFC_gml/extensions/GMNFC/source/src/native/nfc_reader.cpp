#include "nfc_reader.h"

#include <algorithm>
#include <chrono>

namespace gmnfc
{
namespace
{
int g_tag_number = 0; // only used by the one thread that runs

std::string hex(const Bytes& b)
{
    static const char* d = "0123456789abcdef";
    std::string s;
    for (uint8_t v : b) { s += d[v >> 4]; s += d[v & 15]; }
    return s;
}
bool has(const std::vector<std::string>& v, const std::string& s) { return std::find(v.begin(), v.end(), s) != v.end(); }
} // namespace

std::string base64(const Bytes& b)
{
    static const char* a = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    std::string s;
    for (size_t i = 0; i < b.size(); i += 3) {
        uint32_t v = uint32_t(b[i]) << 16;
        if (i + 1 < b.size()) v |= uint32_t(b[i + 1]) << 8;
        if (i + 2 < b.size()) v |= b[i + 2];
        s += a[v >> 18];
        s += a[(v >> 12) & 63];
        s += i + 1 < b.size() ? a[(v >> 6) & 63] : '=';
        s += i + 2 < b.size() ? a[v & 63] : '=';
    }
    return s;
}

Bytes unbase64(const std::string& s)
{
    Bytes b;
    uint32_t v = 0;
    int bits = 0;
    for (char c : s) {
        int n;
        if (c >= 'A' && c <= 'Z') n = c - 'A';
        else if (c >= 'a' && c <= 'z') n = c - 'a' + 26;
        else if (c >= '0' && c <= '9') n = c - '0' + 52;
        else if (c == '+') n = 62;
        else if (c == '/') n = 63;
        else continue;
        v = ((v << 6) | uint32_t(n)) & 0xFFFFFF;
        bits += 6;
        if (bits >= 8) { bits -= 8; b.push_back(uint8_t(v >> bits)); }
    }
    return b;
}

std::string json_text(const std::string& s)
{
    std::string o = "\"";
    for (unsigned char c : s) {
        if (c == '"' || c == '\\') { o += '\\'; o += char(c); }
        else if (c < 32) o += ' ';
        else o += char(c);
    }
    return o + "\"";
}

CardKind classify(const Bytes& atr)
{
    // PC/SC part 3: 3B 8F 80 01 80 4F 0C A0 00 00 03 06 SS NN NN 00 00 00 00 TCK. SS = the standard, NN NN = the chip
    static const uint8_t head[] = {0x3B, 0x8F, 0x80, 0x01, 0x80, 0x4F, 0x0C, 0xA0, 0x00, 0x00, 0x03, 0x06};
    CardKind k;
    if (atr.size() < 15 || !std::equal(std::begin(head), std::end(head), atr.begin())) return k;
    const int standard = atr[12], chip = atr[13] << 8 | atr[14];
    if (standard >= 0x09 && standard <= 0x0C) { k.refused = false; k.kind = 5; }                      // ISO 15693
    else if (standard == 3 && (chip == 0x0003 || chip == 0x003A)) { k.refused = false; k.kind = 2; k.pages = true; } // Ultralight (C), NTAG
    else if (standard == 3 && chip == 0xF004) { k.refused = false; k.kind = 1; }                      // Topaz
    return k;
}

void Worker::start(int presence_ms)
{
    stop();
    quit_ = false;
    first_list_ = true;
    known_.clear();
    refused_.clear();
    reader_.clear();
    thread_ = std::thread([this, presence_ms] { run(presence_ms); });
}

void Worker::stop()
{
    {
        std::lock_guard<std::mutex> l(mutex_);
        quit_ = true;
        requests_.clear();
    }
    wake_.notify_all();
    if (thread_.joinable()) thread_.join();
}

void Worker::request(int number, const std::string& op, int tag, int first, int count, const std::string& data)
{
    {
        std::lock_guard<std::mutex> l(mutex_);
        requests_.push_back({number, op, tag, first, count, unbase64(data)});
    }
    wake_.notify_all();
}

std::vector<std::string> Worker::readers()
{
    std::lock_guard<std::mutex> l(mutex_);
    return readers_;
}

void Worker::answer(int number, int error, const std::string& message, const Bytes& data)
{
    emit_("{\"what\":\"answer\",\"number\":" + std::to_string(number) + ",\"error\":" + std::to_string(error) + ",\"message\":" + json_text(message)
        + ",\"data\":\"" + base64(data) + "\"}");
}

void Worker::lose()
{
    if (reader_.empty()) return;
    backend_->disconnect();
    reader_.clear();
    emit_("{\"what\":\"lost\",\"tag\":" + std::to_string(tag_) + "}");
}

void Worker::run(int presence_ms)
{
    using Clock = std::chrono::steady_clock;
    const auto presence = std::chrono::milliseconds(std::max(50, std::min(presence_ms, 5000)));
    auto list_at = Clock::now();
    for (;;) {
        Request r{};
        bool work_now = false;
        {
            std::unique_lock<std::mutex> l(mutex_);
            if (requests_.empty() && !quit_) wake_.wait_for(l, reader_.empty() ? std::chrono::milliseconds(100) : presence);
            if (quit_) break;
            if (!requests_.empty()) { r = std::move(requests_.front()); requests_.pop_front(); work_now = true; }
        }
        if (work_now) { work(r); continue; }
        if (Clock::now() >= list_at) { list_at = Clock::now() + std::chrono::seconds(1); update_readers(); }
        if (reader_.empty()) { find_card(); continue; }
        bool present = false;
        Bytes atr;
        if (backend_->look(reader_, present, atr) != Code::Ok || !present) lose();
    }
    backend_->disconnect();
    backend_->close();
}

void Worker::update_readers()
{
    std::vector<std::string> now;
    if (backend_->list(now) != Code::Ok) now.clear();
    if (!reader_.empty() && !has(now, reader_)) lose();
    const bool changed = now != known_;
    known_ = now;
    { std::lock_guard<std::mutex> l(mutex_); readers_ = now; }
    if (changed && !first_list_)
        emit_("{\"what\":\"state\",\"enabled\":" + std::string(now.empty() ? "false" : "true") + ",\"message\":"
            + json_text(now.empty() ? "no reader is connected" : "reader: " + now[0]) + "}");
    first_list_ = false;
    refused_.erase(std::remove_if(refused_.begin(), refused_.end(), [&](const std::string& s) { return !has(now, s); }), refused_.end());
}

bool Worker::find_card()
{
    for (const std::string& name : known_) {
        bool present = false;
        Bytes atr;
        if (backend_->look(name, present, atr) != Code::Ok) continue;
        if (!present) { refused_.erase(std::remove(refused_.begin(), refused_.end(), name), refused_.end()); continue; }
        if (has(refused_, name)) continue;
        const CardKind k = classify(atr);
        if (k.refused) {
            refused_.push_back(name); // told once, and nothing is read from it, not even its id
            emit_("{\"what\":\"refused\"}");
            continue;
        }
        open_card(name, k);
        if (!reader_.empty()) return true;
    }
    return false;
}

void Worker::open_card(const std::string& name, const CardKind& k)
{
    if (backend_->connect(name) != Code::Ok) return; // tried again in a moment
    Bytes uid;
    const int e = command({0xFF, 0xCA, 0x00, 0x00, 0x00}, uid);
    if (e != kOk || uid.empty()) { backend_->disconnect(); return; }
    reader_ = name;
    pages_ = k.pages;
    tag_ = ++g_tag_number;
    emit_("{\"what\":\"tag\",\"tag\":" + std::to_string(tag_) + ",\"uid\":\"" + hex(uid) + "\",\"kind\":" + std::to_string(k.kind)
        + ",\"ndef\":\"none\",\"capacity\":0,\"writable\":false,\"can_lock\":false,\"pages\":" + (k.pages ? "true" : "false")
        + ",\"has_data\":false,\"data\":\"\",\"error\":0,\"message\":\"\"}");
}

// One command to the reader. data gets the answer without the two status bytes
int Worker::command(const Bytes& apdu, Bytes& data)
{
    Bytes a;
    const Code c = backend_->transmit(apdu, a);
    data.clear();
    if (c == Code::Removed) return kTagLost;
    if (c != Code::Ok || a.size() < 2) return kIOError;
    if (a[a.size() - 2] == 0x90 && a[a.size() - 1] == 0x00) { data.assign(a.begin(), a.end() - 2); return kOk; }
    // The chip said no, or did not answer. After that many readers need a new connection
    bool present = false;
    Bytes atr;
    if (reader_.empty()) return kIOError;
    if (backend_->look(reader_, present, atr) != Code::Ok || !present) return kTagLost;
    backend_->disconnect();
    if (backend_->connect(reader_) != Code::Ok) return kTagLost;
    return kProtected;
}

// Readers answer with 16 bytes (4 pages); beyond the end of a small chip the count starts again at page 0, so the script
// never asks for more pages than the tag has.
int Worker::read_pages(int first, int count, Bytes& out)
{
    out.clear();
    for (int p = first; p < first + count; p += 4) {
        Bytes d;
        int e = command({0xFF, 0xB0, 0x00, uint8_t(p), 0x10}, d);
        if (e == kProtected && first + count - p < 4) { // the last pages of a chip, on readers that don't start again at 0
            Bytes all;
            for (int q = p; q < first + count; q++) {
                e = command({0xFF, 0xB0, 0x00, uint8_t(q), 0x04}, d);
                if (e != kOk || d.size() < 4) return e == kOk ? kIOError : e;
                all.insert(all.end(), d.begin(), d.begin() + 4);
            }
            d = all;
            e = kOk;
        }
        if (e != kOk) return e;
        const size_t want = size_t(std::min(4, first + count - p)) * 4;
        if (d.size() < want) return kIOError;
        out.insert(out.end(), d.begin(), d.begin() + std::ptrdiff_t(want));
    }
    return kOk;
}

void Worker::work(const Request& r)
{
    const char* gone = "the tag was taken away";
    if (reader_.empty() || r.tag != tag_) { answer(r.number, kTagLost, gone); return; }
    const bool reading = r.op == "pages_read", writing = r.op == "pages_write";
    if (!pages_ || (!reading && !writing)) { answer(r.number, kUnsupported, "this reader can't do that with this tag"); return; }
    const int count = reading ? r.count : int(r.data.size() / 4);
    if (r.first < 0 || count < 1 || r.first + count > 256 || (writing && (r.data.size() % 4 != 0 || r.first < 2))) { answer(r.number, kInvalidArgument, "no such page"); return; }
    int e = kOk;
    Bytes out;
    if (reading) e = read_pages(r.first, count, out);
    for (int i = 0; writing && e == kOk && i < count; i++) {
        Bytes c = {0xFF, 0xD6, 0x00, uint8_t(r.first + i), 0x04}, d;
        c.insert(c.end(), r.data.begin() + i * 4, r.data.begin() + i * 4 + 4);
        e = command(c, d);
    }
    if (e == kOk) { answer(r.number, kOk, "", out); return; }
    answer(r.number, e, e == kTagLost ? gone : e == kProtected ? "the tag refused: these pages are locked or ask for a password" : "the reader failed");
    if (e == kTagLost) lose();
}
} // namespace gmnfc
