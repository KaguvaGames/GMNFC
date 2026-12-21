// ##### extgen :: Auto-generated file do not edit!! #####

#include "GMNFCInternal_native.h"
#include "GMNFCInternal_exports.h"

using namespace gm_structs;
using namespace gm::wire::codec;

static gm::runtime::DispatchQueue __dispatch_queue;

// Internal function used for fetching dispatched function calls to GML
GMEXPORT double __EXT_NATIVE__GMNFC_invocation_handler(char* __ret_buffer, double __ret_buffer_length)
{
    gm::byteio::BufferWriter __bw{ __ret_buffer, static_cast<size_t>(__ret_buffer_length) };
    return __dispatch_queue.fetch(__bw);
}

GMEXPORT char* __EXT_NATIVE____nfc_sdk_info()
{
    static std::string __result;
    __result = __nfc_sdk_info();
    return (char*)__result.c_str();
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_listen(char* __arg_buffer, double __arg_buffer_length)
{
    gm::byteio::BufferReader __br{__arg_buffer, static_cast<size_t>(__arg_buffer_length)};

    // field: on_event, type: Function
    gm::wire::GMFunction on_event = gm::wire::codec::readFunction(__br, &__dispatch_queue);

    __nfc_sdk_listen(on_event);
    return 0;
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_start(char* message, double sound, double presence_ms)
{
    __nfc_sdk_start(message, static_cast<bool>(sound), static_cast<std::int32_t>(presence_ms));
    return 0;
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_stop(char* message, double failed)
{
    __nfc_sdk_stop(message, static_cast<bool>(failed));
    return 0;
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_message(char* message)
{
    __nfc_sdk_message(message);
    return 0;
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_request(char* __arg_buffer, double __arg_buffer_length)
{
    gm::byteio::BufferReader __br{__arg_buffer, static_cast<size_t>(__arg_buffer_length)};

    // field: number, type: Int32
    std::int32_t number = gm::wire::codec::readValue<std::int32_t>(__br);

    // field: op, type: String
    std::string_view op = gm::wire::codec::readValue<std::string_view>(__br);

    // field: tag, type: Int32
    std::int32_t tag = gm::wire::codec::readValue<std::int32_t>(__br);

    // field: first, type: Int32
    std::int32_t first = gm::wire::codec::readValue<std::int32_t>(__br);

    // field: count, type: Int32
    std::int32_t count = gm::wire::codec::readValue<std::int32_t>(__br);

    // field: data, type: String
    std::string_view data = gm::wire::codec::readValue<std::string_view>(__br);

    // field: format, type: Bool
    bool format = gm::wire::codec::readValue<bool>(__br);

    __nfc_sdk_request(number, op, tag, first, count, data, format);
    return 0;
}

GMEXPORT char* __EXT_NATIVE____nfc_sdk_launch()
{
    static std::string __result;
    __result = __nfc_sdk_launch();
    return (char*)__result.c_str();
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_open_settings()
{
    auto&& __result = __nfc_sdk_open_settings();
    return static_cast<double>(__result);
}

GMEXPORT double __EXT_NATIVE____nfc_sdk_shutdown()
{
    __nfc_sdk_shutdown();
    return 0;
}

