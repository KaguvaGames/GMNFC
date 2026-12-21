// ##### extgen :: Auto-generated file do not edit!! #####

#pragma once
#import <Foundation/Foundation.h>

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

@protocol GMNFCInterface <NSObject>
- (std::string)__nfc_sdk_info;
- (void)__nfc_sdk_listen:(gm::wire::GMFunction)on_event;
- (void)__nfc_sdk_start:(std::string_view)message sound:(bool)sound presence_ms:(std::int32_t)presence_ms;
- (void)__nfc_sdk_stop:(std::string_view)message failed:(bool)failed;
- (void)__nfc_sdk_message:(std::string_view)message;
- (void)__nfc_sdk_request:(std::int32_t)number op:(std::string_view)op tag:(std::int32_t)tag first:(std::int32_t)first count:(std::int32_t)count data:(std::string_view)data format:(bool)format;
- (std::string)__nfc_sdk_launch;
- (bool)__nfc_sdk_open_settings;
- (void)__nfc_sdk_shutdown;
@end


@interface GMNFCInternal : NSObject
- (char*)__EXT_NATIVE____nfc_sdk_info;
- (double)__EXT_NATIVE____nfc_sdk_listen:(char*)__arg_buffer arg1:(double)__arg_buffer_length;
- (double)__EXT_NATIVE____nfc_sdk_start:(char*)message arg1:(double)sound arg2:(double)presence_ms;
- (double)__EXT_NATIVE____nfc_sdk_stop:(char*)message arg1:(double)failed;
- (double)__EXT_NATIVE____nfc_sdk_message:(char*)message;
- (double)__EXT_NATIVE____nfc_sdk_request:(char*)__arg_buffer arg1:(double)__arg_buffer_length;
- (char*)__EXT_NATIVE____nfc_sdk_launch;
- (double)__EXT_NATIVE____nfc_sdk_open_settings;
- (double)__EXT_NATIVE____nfc_sdk_shutdown;
- (double)__EXT_NATIVE__GMNFC_invocation_handler:(char*)__ret_buffer arg1:(double)__ret_buffer_length;
@end


