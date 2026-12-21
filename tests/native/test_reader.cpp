// Tests the USB reader's worker with a pretend PC/SC service that holds NTAG213 cards. No reader is needed.
//   c++ -std=c++17 -I <source>/src/native tests/native/test_reader.cpp <source>/src/native/nfc_reader.cpp -o t -pthread && ./t
#include "nfc_reader.h"

#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>

using namespace gmnfc;

static int passed = 0, failed = 0;
static void check(const char* name, bool ok, const std::string& detail = {})
{
    (ok ? passed : failed)++;
    if (!ok) printf("FAIL %s  %s\n", name, detail.c_str());
}

struct World // shared with the worker's thread
{
    std::mutex m;
    std::vector<std::string> readers;
    bool card = false, repeats = true; // repeats: reading past the end starts again at page 0
    Bytes atr, memory = Bytes(180, 0);
    int gone_after = -1;               // commands until the card is pulled away
    std::atomic<int> connects{0}, uid_reads{0};
    std::vector<std::string> events;

    size_t count() { std::lock_guard<std::mutex> l(m); return events.size(); }
    std::string wait(size_t n) // the n-th event
    {
        for (int i = 0; i < 600; i++) {
            { std::lock_guard<std::mutex> l(m); if (events.size() > n) return events[n]; }
            std::this_thread::sleep_for(std::chrono::milliseconds(5));
        }
        return "(nothing)";
    }
};

struct Fake final : public Backend
{
    World& w;
    bool connected = false, broken = false; // broken: a chip that said no is silent until the next connection
    explicit Fake(World& world) : w(world) {}
    bool available(std::string&) override { return true; }
    Code list(std::vector<std::string>& r) override { std::lock_guard<std::mutex> l(w.m); r = w.readers; return Code::Ok; }
    Code look(const std::string&, bool& present, Bytes& atr) override { std::lock_guard<std::mutex> l(w.m); present = w.card; atr = w.atr; return Code::Ok; }
    Code connect(const std::string&) override
    {
        std::lock_guard<std::mutex> l(w.m);
        broken = false;
        connected = w.card;
        w.connects++;
        return w.card ? Code::Ok : Code::Removed;
    }
    Code transmit(const Bytes& c, Bytes& a) override
    {
        std::lock_guard<std::mutex> l(w.m);
        if (w.gone_after == 0) { w.card = false; w.gone_after = -1; }
        if (w.gone_after > 0) w.gone_after--;
        if (!w.card || !connected) return Code::Removed;
        const Bytes no = {0x63, 0x00};
        if (broken) { a = no; return Code::Ok; }
        if (c[1] == 0xCA) { w.uid_reads++; a = {0x04, 1, 2, 3, 4, 5, 6, 0x90, 0}; return Code::Ok; }
        const int page = c[3], bytes = c[4];
        if (c[1] == 0xB0) {
            if (page >= 45 || (!w.repeats && page * 4 + bytes > 180)) { broken = true; a = no; return Code::Ok; }
            for (int i = 0; i < bytes; i++) a.push_back(w.memory[size_t(page * 4 + i) % 180]);
        }
        else if (c[1] == 0xD6) {
            if (page >= 45 || page == 10) { broken = true; a = no; return Code::Ok; } // page 10 plays a locked page
            std::copy(c.begin() + 5, c.begin() + 9, w.memory.begin() + page * 4);
        }
        a.push_back(0x90);
        a.push_back(0);
        return Code::Ok;
    }
    void disconnect() override { connected = false; }
    void close() override {}
};

static bool has(const std::string& s, const char* part) { return s.find(part) != std::string::npos; }
static Bytes atr(int standard, int chip) { return {0x3B, 0x8F, 0x80, 1, 0x80, 0x4F, 0x0C, 0xA0, 0, 0, 3, 6, uint8_t(standard), uint8_t(chip >> 8), uint8_t(chip), 0, 0, 0, 0, 0x68}; }

int main()
{
    // what is refused
    check("NTAG", !classify(atr(3, 0x0003)).refused && classify(atr(3, 0x0003)).pages && classify(atr(3, 0x0003)).kind == 2);
    check("ISO 15693", !classify(atr(0x0B, 0x0014)).refused && !classify(atr(0x0B, 0x0014)).pages);
    check("MIFARE Classic", classify(atr(3, 0x0001)).refused && classify(atr(3, 0x0002)).refused);
    check("FeliCa", classify(atr(0x11, 0x003B)).refused);
    check("a bank card in a slot", classify({0x3B, 0x6E, 0, 0, 0x80, 0x31, 0x80, 0x66, 0xB0, 0x84, 0x0C, 1, 0x6E, 1, 0x83, 0, 0x90, 0}).refused);
    check("a passport or DESFire", classify({0x3B, 0x81, 0x80, 1, 0x80, 0x80}).refused);
    check("no answer", classify({}).refused);
    for (int n = 0; n < 9; n++) {
        Bytes b(size_t(n), 0);
        for (int i = 0; i < n; i++) b[size_t(i)] = uint8_t(i * 91 + 200);
        check("base64", unbase64(base64(b)) == b);
    }
    check("base64 vector", base64({'f', 'o', 'o', 'b', 'a'}) == "Zm9vYmE=");
    check("JSON text", json_text("a\"b\\c\n") == "\"a\\\"b\\\\c \"");

    World w;
    for (size_t i = 0; i < w.memory.size(); i++) w.memory[i] = uint8_t(i);
    Worker k(std::make_unique<Fake>(w), [&](const std::string& s) { std::lock_guard<std::mutex> l(w.m); w.events.push_back(s); });
    size_t n = 0;
    auto set = [&](auto f) { std::lock_guard<std::mutex> l(w.m); f(); };
    auto quiet = [&](const char* name) { std::this_thread::sleep_for(std::chrono::milliseconds(250)); check(name, w.count() == n, w.count() > n ? w.wait(n) : ""); };
    auto pages = [](int first, int count) { Bytes b; for (int i = first * 4; i < (first + count) * 4; i++) b.push_back(uint8_t(i)); return "\"data\":\"" + base64(b) + "\""; };

    k.start(50);
    quiet("no reader: quiet");
    set([&] { w.readers = {"Desk Reader"}; });
    std::string e = w.wait(n++);
    check("a reader is plugged in", has(e, "\"state\"") && has(e, "true") && has(e, "Desk Reader"), e);
    check("its name", k.readers().size() == 1);
    set([&] { w.atr = {0x3B, 0x81, 0x80, 1, 0x80, 0x80}; w.card = true; });
    e = w.wait(n++);
    check("a passport is refused", e == "{\"what\":\"refused\"}", e);
    quiet("and told once");
    check("nothing was read from it", w.connects == 0 && w.uid_reads == 0);
    set([&] { w.card = false; });
    std::this_thread::sleep_for(std::chrono::milliseconds(250));
    set([&] { w.atr = atr(3, 3); w.card = true; });
    e = w.wait(n++);
    check("an NTAG213", has(e, "\"tag\":1") && has(e, "\"uid\":\"04010203040506\"") && has(e, "\"pages\":true"), e);
    k.request(1, "pages_read", 1, 0, 8, "");
    e = w.wait(n++);
    check("read 8 pages", has(e, "\"number\":1,\"error\":0") && has(e, pages(0, 8).c_str()), e);
    k.request(2, "pages_read", 1, 42, 3, "");
    e = w.wait(n++);
    check("read the last 3 pages", has(e, "\"error\":0") && has(e, pages(42, 3).c_str()), e);
    set([&] { w.repeats = false; });
    k.request(3, "pages_read", 1, 41, 4, "");
    e = w.wait(n++);
    check("the last 4 pages", has(e, "\"error\":0") && has(e, pages(41, 4).c_str()), e);
    k.request(4, "pages_read", 1, 40, 5, "");
    e = w.wait(n++);
    check("the last 5 pages, a reader that stops at the end", has(e, "\"error\":0") && has(e, pages(40, 5).c_str()), e);
    k.request(5, "pages_read", 1, 200, 4, "");
    e = w.wait(n++);
    check("pages that the chip hasn't", has(e, "\"error\":-12"), e);
    k.request(6, "pages_read", 1, 0, 1, "");
    e = w.wait(n++);
    check("the next request works after that", has(e, "\"error\":0") && has(e, pages(0, 1).c_str()), e);
    k.request(7, "pages_write", 1, 8, 0, base64({9, 8, 7, 6, 5, 4, 3, 2}));
    e = w.wait(n++);
    check("write 2 pages", has(e, "\"error\":0"), e);
    set([&] { check("they are on the card", w.memory[32] == 9 && w.memory[39] == 2 && w.memory[40] == 40); });
    k.request(8, "pages_write", 1, 10, 0, base64({1, 1, 1, 1}));
    e = w.wait(n++);
    check("a locked page", has(e, "\"error\":-12"), e);
    struct { int first; std::string op, data; } bad[] = {{1, "pages_write", base64({1, 2, 3, 4})}, {5, "pages_write", base64({1, 2, 3})}, {5, "pages_write", ""}, {-1, "pages_read", ""}, {300, "pages_read", ""}};
    for (auto& b : bad) { k.request(9, b.op, 1, b.first, 4, b.data); e = w.wait(n++); check("a request that makes no sense", has(e, "\"error\":-14"), e); }
    k.request(10, "read", 1, 0, 0, "");
    e = w.wait(n++);
    check("whole messages are the phone's work", has(e, "\"error\":-1,"), e);
    k.request(11, "pages_read", 99, 0, 4, "");
    e = w.wait(n++);
    check("a tag from before", has(e, "\"error\":-8"), e);
    set([&] { w.gone_after = 2; });
    k.request(12, "pages_write", 1, 20, 0, base64(Bytes(40, 7)));
    e = w.wait(n++);
    check("pulled away while writing", has(e, "\"number\":12,\"error\":-8"), e);
    e = w.wait(n++);
    check("and lost", e == "{\"what\":\"lost\",\"tag\":1}", e);
    quiet("told once");
    set([&] { w.card = true; });
    e = w.wait(n++);
    check("there again, with a new number", has(e, "\"tag\":2"), e);
    set([&] { w.card = false; });
    e = w.wait(n++);
    check("taken away", e == "{\"what\":\"lost\",\"tag\":2}", e);
    set([&] { w.card = true; });
    n++;
    w.wait(n - 1);
    set([&] { w.readers.clear(); w.card = false; });
    e = w.wait(n++);
    check("unplugged with a card on it: lost", has(e, "lost"), e);
    e = w.wait(n++);
    check("then the reader", has(e, "\"enabled\":false"), e);
    for (int i = 0; i < 20; i++) k.request(20 + i, "pages_read", 3, 0, 4, "");
    const auto t = std::chrono::steady_clock::now();
    k.stop();
    check("stop does not hang", std::chrono::steady_clock::now() - t < std::chrono::seconds(1));
    n = w.count();
    std::this_thread::sleep_for(std::chrono::milliseconds(150));
    check("nothing comes after stop", w.count() == n);
    for (int i = 0; i < 30; i++) { k.start(50); k.stop(); }
    set([&] { w.readers = {"Desk Reader"}; });
    n = w.count();
    k.start(50);
    quiet("a reader that is there at the start is no news");
    k.stop();
    k.stop();

    // the real PC/SC of this machine: only that it answers
    auto real = make_backend();
    std::string why;
    std::vector<std::string> readers;
    const bool there = real->available(why);
    const Code c = there ? real->list(readers) : Code::NoService;
    printf("INFO this machine's PC/SC: %s, answer %d, %d readers\n", there ? "there" : why.c_str(), int(c), int(readers.size()));
    printf("%d passed, %d failed\nRESULT=%s\n", passed, failed, failed ? "FAIL" : "PASS");
    return failed ? 1 : 0;
}
