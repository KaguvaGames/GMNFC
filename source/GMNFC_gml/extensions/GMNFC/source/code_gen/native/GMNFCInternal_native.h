// ##### extgen :: Auto-generated file do not edit!! #####

#pragma once
#include <cstdint>
#include <string_view>
#include <vector>
#include <array>
#include <optional>
#include "core/GMExtWire.h"

namespace gm_consts
{
}


namespace gm_enums
{
}


namespace gm_structs
{

}

namespace gm::wire::codec
{
}

namespace gm::wire::details
{
}

std::string __nfc_sdk_info();
void __nfc_sdk_listen(const gm::wire::GMFunction& on_event);
void __nfc_sdk_start(std::string_view message, bool sound, std::int32_t presence_ms);
void __nfc_sdk_stop(std::string_view message, bool failed);
void __nfc_sdk_message(std::string_view message);
void __nfc_sdk_request(std::int32_t number, std::string_view op, std::int32_t tag, std::int32_t first, std::int32_t count, std::string_view data, bool format);
std::string __nfc_sdk_launch();
bool __nfc_sdk_open_settings();
void __nfc_sdk_shutdown();
