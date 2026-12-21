// ##### extgen :: Auto-generated file do not edit!! #####

#import <objc/runtime.h>
#import "core/GMExtUtils.h"
#import "GMNFCInternal_ios.h"


extern "C" const char* extOptGetString(char* _ext, char* _opt);

// Adapter: matches const signature expected by the C++ API
static const char* ExtOptGetString(const char* ext, const char* opt)
{
    return extOptGetString(const_cast<char*>(ext), const_cast<char*>(opt));
}

extern "C" const char* extGetVersion(char* _ext);

// Adapter: matches const signature expected by the C++ API
static const char* ExtGetVersion(const char* ext)
{
    return extGetVersion(const_cast<char*>(ext));
}

static BOOL GMIsSubclassOf(Class cls, Class base)
{
    for (Class c = cls; c != Nil; c = class_getSuperclass(c)) {
        if (c == base) return YES;
    }
    return NO;
}

static void GMInjectSelectorsIntoSubclass(Class subclass, Class base)
{
    // Build set of methods already defined on subclass
    unsigned subCount = 0;
    Method *subList = class_copyMethodList(subclass, &subCount);

    CFMutableSetRef owned = CFSetCreateMutable(kCFAllocatorDefault, 0, NULL);
    for (unsigned i = 0; i < subCount; ++i) {
        CFSetAddValue(owned, method_getName(subList[i]));
    }

    // Walk base class methods
    unsigned baseCount = 0;
    Method *baseList = class_copyMethodList(base, &baseCount);

    for (unsigned i = 0; i < baseCount; ++i) {
        SEL sel = method_getName(baseList[i]);
        const char *name = sel_getName(sel);

        // Only inject extension selectors (methods prefixed with __EXT_NATIVE__)
        if (!name || strncmp(name, "__EXT_NATIVE__", 13) != 0) continue;

        // Add only if subclass doesn't already have it
        if (!CFSetContainsValue(owned, sel)) {
            IMP imp = method_getImplementation(baseList[i]);
            const char *types = method_getTypeEncoding(baseList[i]);
            if (class_addMethod(subclass, sel, imp, types)) {
                CFSetAddValue(owned, sel);
            }
        }
    }

    if (subList) free(subList);
    if (baseList) free(baseList);
    if (owned) CFRelease(owned);
}

@interface GMNFCInternal ()
{
    gm::runtime::DispatchQueue __dispatch_queue;
    id<GMNFCInterface> __impl;
}@end


@implementation GMNFCInternal

+ (void)load
{
    // Find all loaded classes
    int num = objc_getClassList(NULL, 0);
    if (num <= 0) return;

    Class *classes = (Class *)malloc(sizeof(Class) * (unsigned)num);
    num = objc_getClassList(classes, num);

    Class base = [GMNFCInternal class];

    for (int i = 0; i < num; ++i) {
        Class cls = classes[i];
        if (cls == base) continue;

        // We only care about direct or indirect subclasses
        if (GMIsSubclassOf(cls, base)) {
            GMInjectSelectorsIntoSubclass(cls, base);
        }
    }

    free(classes);

    gm::details::GMRTRunnerInterface ri{};
    ri.ExtOptGetString = &ExtOptGetString;
    ri.ExtGetVersion = &ExtGetVersion;
    GMExtensionInitialise(&ri, sizeof(ri));
}

- (instancetype)init
{
    self = [super init];
    if (self)
    {
        __impl = (id<GMNFCInterface>)self;
    }
    return self;
}
- (char*)__EXT_NATIVE____nfc_sdk_info
{
    static std::string __result;
    __result = [__impl __nfc_sdk_info];

    return (char*)__result.c_str();
}

- (double)__EXT_NATIVE____nfc_sdk_listen:(char*)__arg_buffer arg1:(double)__arg_buffer_length
{
    gm::byteio::BufferReader __br{__arg_buffer, static_cast<size_t>(__arg_buffer_length)};

    // field: on_event, type: Function
    gm::wire::GMFunction on_event = gm::wire::codec::readFunction(__br, &__dispatch_queue);

    [__impl __nfc_sdk_listen:on_event];

    return 0;
}

- (double)__EXT_NATIVE____nfc_sdk_start:(char*)message arg1:(double)sound arg2:(double)presence_ms
{
    [__impl __nfc_sdk_start:message sound:static_cast<bool>(sound) presence_ms:static_cast<std::int32_t>(presence_ms)];

    return 0;
}

- (double)__EXT_NATIVE____nfc_sdk_stop:(char*)message arg1:(double)failed
{
    [__impl __nfc_sdk_stop:message failed:static_cast<bool>(failed)];

    return 0;
}

- (double)__EXT_NATIVE____nfc_sdk_message:(char*)message
{
    [__impl __nfc_sdk_message:message];

    return 0;
}

- (double)__EXT_NATIVE____nfc_sdk_request:(char*)__arg_buffer arg1:(double)__arg_buffer_length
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

    [__impl __nfc_sdk_request:number op:op tag:tag first:first count:count data:data format:format];

    return 0;
}

- (char*)__EXT_NATIVE____nfc_sdk_launch
{
    static std::string __result;
    __result = [__impl __nfc_sdk_launch];

    return (char*)__result.c_str();
}

- (double)__EXT_NATIVE____nfc_sdk_open_settings
{
    bool __result = [__impl __nfc_sdk_open_settings];

    return static_cast<double>(__result);
}

- (double)__EXT_NATIVE____nfc_sdk_shutdown
{
    [__impl __nfc_sdk_shutdown];

    return 0;
}

// Internal function used for fetching dispatched function calls to GML
- (double)__EXT_NATIVE__GMNFC_invocation_handler:(char*)__ret_buffer arg1:(double)__ret_buffer_length
{
    gm::byteio::BufferWriter __bw{ __ret_buffer, static_cast<size_t>(__ret_buffer_length) };
    return __dispatch_queue.fetch(__bw);
}

@end

