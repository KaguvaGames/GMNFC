// USB readers on Windows, macOS and Linux. The Worker is the same everywhere; a Backend talks to the system's PC/SC service
// (or, in tests/native, to a pretend one).
#pragma once
#include <condition_variable>
#include <cstdint>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace gmnfc
{
using Bytes = std::vector<uint8_t>;

// NFCError of the script GMNFC_functions
enum Error { kOk = 0, kUnsupported = -1, kNoReader = -2, kTagLost = -8, kProtected = -12, kInvalidArgument = -14, kCancelled = -17, kIOError = -20 };

enum class Code { Ok, NoService, NoReaders, Removed, Failed };

struct Backend
{
    virtual ~Backend() = default;
    virtual bool available(std::string& why) = 0;                              // is there a PC/SC library at all?
    virtual Code list(std::vector<std::string>& readers) = 0;
    virtual Code look(const std::string& reader, bool& present, Bytes& atr) = 0; // is there a card? does not touch it
    virtual Code connect(const std::string& reader) = 0;
    virtual Code transmit(const Bytes& command, Bytes& answer) = 0;
    virtual void disconnect() = 0;
    virtual void close() = 0;
};
std::unique_ptr<Backend> make_backend(); // nfc_pcsc.cpp

// What the reader's answer-to-reset says about a card. Everything that is not a plain memory chip of the kinds used for
// stickers and toys is refused: contact cards, bank cards, passports, MIFARE Classic, FeliCa, DESFire.
struct CardKind { bool refused = true; int kind = 0; bool pages = false; };
CardKind classify(const Bytes& atr);

std::string base64(const Bytes& data);
Bytes unbase64(const std::string& text);
std::string json_text(const std::string& text);

class Worker
{
public:
    using Emit = std::function<void(const std::string&)>;
    Worker(std::unique_ptr<Backend> backend, Emit emit) : backend_(std::move(backend)), emit_(std::move(emit)) {}
    ~Worker() { stop(); }
    void start(int presence_ms);
    void stop(); // joins the thread; no event comes after it
    void request(int number, const std::string& op, int tag, int first, int count, const std::string& data);
    std::vector<std::string> readers();

private:
    struct Request { int number; std::string op; int tag; int first; int count; Bytes data; };
    void run(int presence_ms);
    void answer(int number, int error, const std::string& message, const Bytes& data = {});
    void lose();
    void update_readers();
    bool find_card();
    void open_card(const std::string& reader, const CardKind& kind);
    void work(const Request& r);
    int command(const Bytes& apdu, Bytes& data);
    int read_pages(int first, int count, Bytes& out);

    std::unique_ptr<Backend> backend_;
    Emit emit_;
    std::thread thread_;
    std::mutex mutex_;
    std::condition_variable wake_;
    std::deque<Request> requests_;
    bool quit_ = false;
    std::vector<std::string> readers_;  // guarded by mutex_
    // the thread's own
    std::vector<std::string> known_, refused_;
    bool first_list_ = true;
    std::string reader_;                // where the card is, "" = no card
    int tag_ = 0;
    bool pages_ = false;
};
} // namespace gmnfc
