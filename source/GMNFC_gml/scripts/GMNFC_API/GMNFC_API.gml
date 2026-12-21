// ##### extgen :: Auto-generated file do not edit!! #####

// #####################################################################
// # Macros
// #####################################################################

// #####################################################################
// # Enums
// #####################################################################

// #####################################################################
// # Constructors
// #####################################################################

// #####################################################################
// # Codecs
// #####################################################################

// #####################################################################
// # Functions
// #####################################################################

// Skipping function __nfc_sdk_info (no wrapper is required)


/**
 * @param {Function} _on_event
 */
function __nfc_sdk_listen(_on_event)
{
    var __available__ = __GMNFC_is_available();
    if (!__available__) return;

    var __dispatcher__ = __GMNFC_get_dispatcher();

    var __args_buffer__ = __ext_core_get_args_buffer();

    // param: _on_event, type: Function
    if (!is_callable(_on_event)) show_error($"{_GMFUNCTION_} :: _on_event expected callable type", true);
    var _on_event_handle = __ext_core_function_register(_on_event, __dispatcher__);
    buffer_write(__args_buffer__, buffer_u64, _on_event_handle);

    var __return_value__ = ____nfc_sdk_listen(buffer_get_address(__args_buffer__), buffer_tell(__args_buffer__));

    return __return_value__;
}

// Skipping function __nfc_sdk_start (no wrapper is required)


// Skipping function __nfc_sdk_stop (no wrapper is required)


// Skipping function __nfc_sdk_message (no wrapper is required)


/**
 * @param {Real} _number
 * @param {String} _op
 * @param {Real} _tag
 * @param {Real} _first
 * @param {Real} _count
 * @param {String} _data
 * @param {Bool} _format
 */
function __nfc_sdk_request(_number, _op, _tag, _first, _count, _data, _format)
{
    var __available__ = __GMNFC_is_available();
    if (!__available__) return;

    var __args_buffer__ = __ext_core_get_args_buffer();

    // param: _number, type: Int32
    if (!is_numeric(_number)) show_error($"{_GMFUNCTION_} :: _number expected number", true);
    buffer_write(__args_buffer__, buffer_s32, _number);

    // param: _op, type: String
    if (!is_string(_op)) show_error($"{_GMFUNCTION_} :: _op expected string", true);
    buffer_write(__args_buffer__, buffer_u32, string_byte_length(_op));
    buffer_write(__args_buffer__, buffer_string, _op);

    // param: _tag, type: Int32
    if (!is_numeric(_tag)) show_error($"{_GMFUNCTION_} :: _tag expected number", true);
    buffer_write(__args_buffer__, buffer_s32, _tag);

    // param: _first, type: Int32
    if (!is_numeric(_first)) show_error($"{_GMFUNCTION_} :: _first expected number", true);
    buffer_write(__args_buffer__, buffer_s32, _first);

    // param: _count, type: Int32
    if (!is_numeric(_count)) show_error($"{_GMFUNCTION_} :: _count expected number", true);
    buffer_write(__args_buffer__, buffer_s32, _count);

    // param: _data, type: String
    if (!is_string(_data)) show_error($"{_GMFUNCTION_} :: _data expected string", true);
    buffer_write(__args_buffer__, buffer_u32, string_byte_length(_data));
    buffer_write(__args_buffer__, buffer_string, _data);

    // param: _format, type: Bool
    if (!is_bool(_format)) show_error($"{_GMFUNCTION_} :: _format expected bool", true);
    buffer_write(__args_buffer__, buffer_bool, _format);

    var __return_value__ = ____nfc_sdk_request(buffer_get_address(__args_buffer__), buffer_tell(__args_buffer__));

    return __return_value__;
}

// Skipping function __nfc_sdk_launch (no wrapper is required)


// Skipping function __nfc_sdk_open_settings (no wrapper is required)


// Skipping function __nfc_sdk_shutdown (no wrapper is required)


/// @ignore
function __GMNFC_get_decoders()
{
    static __decoders__ = [];
    return __decoders__;
}
/// @ignore
function __GMNFC_get_dispatcher()
{
    static __dispatcher__ = new __GMNativeFunctionDispatcher(__GMNFC_invocation_handler, __GMNFC_get_decoders());
    return __dispatcher__;
}
/// @ignore
function __GMNFC_is_available()
{
    static __available__ = extension_exists("GMNFC");
    return __available__;
}
// #####################################################################
// # Exports
// #####################################################################

#export __nfc_sdk_listen, __nfc_sdk_request
