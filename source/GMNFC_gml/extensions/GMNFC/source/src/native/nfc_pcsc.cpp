// PC/SC: winscard on Windows, the PCSC framework on macOS, pcsc-lite on Linux. pcsc-lite is loaded when it is needed, so
// the game also starts on a Linux without it.
#include "nfc_reader.h"

#include <algorithm>
#include <cstring>
#include <type_traits>

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <winscard.h>
#pragma comment(lib, "winscard.lib")
using Status = LONG;
using Number = DWORD;
#define SC(name) ::name
#define SCA(name) ::name##A
using ReaderState = SCARD_READERSTATEA;
#elif defined(__APPLE__)
#include <PCSC/winscard.h>
#include <PCSC/wintypes.h>
using Status = int32_t;
using Number = uint32_t;
#define SC(name) ::name
#define SCA(name) ::name
using ReaderState = SCARD_READERSTATE;
#else
#include <dlfcn.h>
// The part of pcsc-lite's interface that is used here (its DWORD and LONG are the size of a long)
using Status = long;
using Number = unsigned long;
using SCARDCONTEXT = long;
using SCARDHANDLE = long;
struct SCARD_IO_REQUEST { unsigned long dwProtocol; unsigned long cbPciLength; };
struct ReaderState
{
    const char* szReader;
    void* pvUserData;
    Number dwCurrentState, dwEventState, cbAtr;
    unsigned char rgbAtr[33];
};
constexpr Number SCARD_SCOPE_USER = 0, SCARD_SHARE_SHARED = 2, SCARD_PROTOCOL_T0 = 1, SCARD_PROTOCOL_T1 = 2, SCARD_RESET_CARD = 1;
constexpr Number SCARD_STATE_UNAWARE = 0, SCARD_STATE_PRESENT = 0x20, SCARD_STATE_MUTE = 0x200;
constexpr Status SCARD_S_SUCCESS = 0;
constexpr uint32_t SCARD_E_NO_READERS_AVAILABLE = 0x8010002Eu, SCARD_E_NO_SMARTCARD = 0x8010000Cu, SCARD_W_REMOVED_CARD = 0x80100069u,
    SCARD_W_RESET_CARD = 0x80100068u, SCARD_E_READER_UNAVAILABLE = 0x80100017u, SCARD_W_UNPOWERED_CARD = 0x80100067u, SCARD_W_UNRESPONSIVE_CARD = 0x80100066u,
    SCARD_E_NO_SERVICE = 0x8010001Du, SCARD_E_SERVICE_STOPPED = 0x8010001Eu, SCARD_E_INVALID_HANDLE = 0x80100003u;
namespace
{
struct Lib
{
    Status (*SCardEstablishContext)(Number, const void*, const void*, SCARDCONTEXT*) = nullptr;
    Status (*SCardReleaseContext)(SCARDCONTEXT) = nullptr;
    Status (*SCardListReaders)(SCARDCONTEXT, const char*, char*, Number*) = nullptr;
    Status (*SCardGetStatusChange)(SCARDCONTEXT, Number, ReaderState*, Number) = nullptr;
    Status (*SCardConnect)(SCARDCONTEXT, const char*, Number, Number, SCARDHANDLE*, Number*) = nullptr;
    Status (*SCardDisconnect)(SCARDHANDLE, Number) = nullptr;
    Status (*SCardTransmit)(SCARDHANDLE, const SCARD_IO_REQUEST*, const unsigned char*, Number, SCARD_IO_REQUEST*, unsigned char*, Number*) = nullptr;
    bool ok = false;
    Lib()
    {
        void* h = dlopen("libpcsclite.so.1", RTLD_NOW | RTLD_LOCAL);
        if (!h) return;
        ok = true;
        auto get = [&](auto& f, const char* name) { f = reinterpret_cast<std::remove_reference_t<decltype(f)>>(dlsym(h, name)); ok = ok && f; };
        get(SCardEstablishContext, "SCardEstablishContext");
        get(SCardReleaseContext, "SCardReleaseContext");
        get(SCardListReaders, "SCardListReaders");
        get(SCardGetStatusChange, "SCardGetStatusChange");
        get(SCardConnect, "SCardConnect");
        get(SCardDisconnect, "SCardDisconnect");
        get(SCardTransmit, "SCardTransmit");
    }
};
Lib& lib() { static Lib l; return l; }
} // namespace
#define SC(name) lib().name
#define SCA(name) lib().name
#endif

namespace gmnfc
{
namespace
{
class Pcsc final : public Backend
{
public:
    ~Pcsc() override { disconnect(); close(); }

    bool available(std::string& why) override
    {
#if !defined(_WIN32) && !defined(__APPLE__)
        if (!lib().ok) { why = "pcsc-lite is not installed (package libpcsclite1 and pcscd)"; return false; }
#endif
        (void)why;
        return true;
    }

    Code list(std::vector<std::string>& readers) override
    {
        readers.clear();
        if (!open()) return Code::NoService;
        Number size = 0;
        Status s = SCA(SCardListReaders)(context_, nullptr, nullptr, &size);
        if (is(s, uint32_t(SCARD_E_NO_READERS_AVAILABLE))) return Code::Ok;
        if (s != SCARD_S_SUCCESS) { check(s); return Code::Failed; }
        std::vector<char> names(size_t(size) + 2, 0);
        s = SCA(SCardListReaders)(context_, nullptr, names.data(), &size);
        if (is(s, uint32_t(SCARD_E_NO_READERS_AVAILABLE))) return Code::Ok;
        if (s != SCARD_S_SUCCESS) { check(s); return Code::Failed; }
        for (const char* p = names.data(); *p; p += strlen(p) + 1) readers.emplace_back(p);
        return Code::Ok;
    }

    Code look(const std::string& reader, bool& present, Bytes& atr) override
    {
        present = false;
        atr.clear();
        if (!open()) return Code::NoService;
        ReaderState state{};
        state.szReader = reader.c_str();
        state.dwCurrentState = SCARD_STATE_UNAWARE;
        const Status s = SCA(SCardGetStatusChange)(context_, 0, &state, 1);
        if (s != SCARD_S_SUCCESS) { check(s); return Code::Failed; }
        present = (state.dwEventState & SCARD_STATE_PRESENT) != 0 && (state.dwEventState & SCARD_STATE_MUTE) == 0;
        if (present) atr.assign(state.rgbAtr, state.rgbAtr + std::min<size_t>(size_t(state.cbAtr), sizeof state.rgbAtr));
        return Code::Ok;
    }

    Code connect(const std::string& reader) override
    {
        disconnect();
        if (!open()) return Code::NoService;
        const Status s = SCA(SCardConnect)(context_, reader.c_str(), SCARD_SHARE_SHARED, SCARD_PROTOCOL_T0 | SCARD_PROTOCOL_T1, &card_, &protocol_);
        connected_ = s == SCARD_S_SUCCESS;
        return connected_ ? Code::Ok : code(s);
    }

    Code transmit(const Bytes& command, Bytes& answer) override
    {
        answer.clear();
        if (!connected_) return Code::Removed;
        SCARD_IO_REQUEST io{};
        io.dwProtocol = protocol_;
        io.cbPciLength = sizeof io;
        unsigned char buffer[258];
        Number size = sizeof buffer;
        const Status s = SC(SCardTransmit)(card_, &io, command.data(), Number(command.size()), nullptr, buffer, &size);
        if (s != SCARD_S_SUCCESS) return code(s);
        answer.assign(buffer, buffer + size);
        return Code::Ok;
    }

    void disconnect() override
    {
        if (connected_) SC(SCardDisconnect)(card_, SCARD_RESET_CARD);
        connected_ = false;
    }

    void close() override
    {
        if (opened_) SC(SCardReleaseContext)(context_);
        opened_ = false;
    }

private:
    static bool is(Status s, uint32_t what) { return uint32_t(s) == what; } // 32 bits count: pcsc-lite's LONG has 64

    bool open()
    {
        std::string why;
        if (opened_) return true;
        if (!available(why)) return false;
        opened_ = SC(SCardEstablishContext)(SCARD_SCOPE_USER, nullptr, nullptr, &context_) == SCARD_S_SUCCESS;
        return opened_;
    }

    // Windows stops the service when the last reader is gone: then the context is useless and a new one is needed
    void check(Status s)
    {
        if (is(s, uint32_t(SCARD_E_SERVICE_STOPPED)) || is(s, uint32_t(SCARD_E_NO_SERVICE)) || is(s, uint32_t(SCARD_E_INVALID_HANDLE))) { disconnect(); close(); }
    }

    static Code code(Status s)
    {
        for (uint32_t gone : {uint32_t(SCARD_W_REMOVED_CARD), uint32_t(SCARD_E_NO_SMARTCARD), uint32_t(SCARD_W_RESET_CARD), uint32_t(SCARD_E_READER_UNAVAILABLE),
                 uint32_t(SCARD_W_UNPOWERED_CARD), uint32_t(SCARD_W_UNRESPONSIVE_CARD)})
            if (is(s, gone)) return Code::Removed;
        return Code::Failed;
    }

    SCARDCONTEXT context_{};
    SCARDHANDLE card_{};
    Number protocol_ = 0;
    bool opened_ = false, connected_ = false;
};
} // namespace

std::unique_ptr<Backend> make_backend() { return std::make_unique<Pcsc>(); }
} // namespace gmnfc
