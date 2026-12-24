// GMNFC on iOS: Core NFC's tag session (NFCTagReaderSession). The contract is in spec.gmidl. Everything runs on one queue;
// the events go to the game through one callback.
#import "GMNFC_ios.h"
#import <CoreNFC/CoreNFC.h>

#include <mutex>
#include <optional>
#include <string>

namespace
{
// NFCError of the script GMNFC_functions
enum { kOk = 0, kUnsupported = -1, kNoPermission = -4, kBusy = -6, kTagLost = -8, kTooBig = -10, kReadOnly = -11, kProtected = -12,
    kInvalidArgument = -14, kCancelled = -17, kTimeout = -18, kIOError = -20 };

std::mutex g_mutex; // guards the listener
std::optional<gm::wire::GMFunction> g_listener;
NSInteger g_tag_number = 0;

NSString* to_ns(std::string_view s)
{
    NSString* n = [[NSString alloc] initWithBytes:s.data() length:s.size() encoding:NSUTF8StringEncoding];
    return n ?: @"";
}
std::string json(NSDictionary* d)
{
    NSData* data = [NSJSONSerialization dataWithJSONObject:d options:0 error:nil];
    return data ? std::string(static_cast<const char*>(data.bytes), data.length) : std::string();
}
void emit(NSDictionary* d)
{
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_listener) g_listener->call(json(d));
}
NSString* hex(NSData* d)
{
    NSMutableString* s = [NSMutableString string];
    const uint8_t* b = static_cast<const uint8_t*>(d.bytes);
    for (NSUInteger i = 0; i < d.length; i++) [s appendFormat:@"%02x", b[i]];
    return s;
}
NSString* const kGone = @"the tag was taken away";
NSString* const kRefusedPage = @"the tag refused: these pages are locked or ask for a password";
} // namespace

// One scan. A new object for each: answers of an old session can't reach a new one
@interface GMNFCScan : NSObject <NFCTagReaderSessionDelegate>
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, strong) NFCTagReaderSession* session;
@property(nonatomic, strong) id<NFCTag> tag;
@property(nonatomic) NSInteger tagNumber;
@property(nonatomic) NSInteger presence;
@property(nonatomic) BOOL over;
@end

@implementation GMNFCScan

- (void)startWithText:(NSString*)message presence:(NSInteger)ms
{
    self.queue = dispatch_queue_create("com.kaguva.gmnfc", DISPATCH_QUEUE_SERIAL);
    self.presence = ms;
    // Not FeliCa (iso18092): it needs a list of system codes, and those cards are for travel and payments
    self.session = [[NFCTagReaderSession alloc] initWithPollingOption:(NFCPollingISO14443 | NFCPollingISO15693) delegate:self queue:self.queue];
    if (!self.session) { [self finish:kUnsupported message:@"iOS did not open an NFC session"]; return; }
    self.session.alertMessage = message;
    [self.session beginSession];
}

- (void)finish:(int)error message:(NSString*)message
{
    if (self.over) return;
    self.over = YES;
    self.tag = nil;
    emit(@{@"what": @"stopped", @"error": @(error), @"message": message ?: @""});
}

- (void)stopWithText:(NSString*)message failed:(BOOL)failed
{
    dispatch_async(self.queue, ^{
        NFCTagReaderSession* s = self.session;
        BOOL open = !self.over;
        self.over = YES; // the game asked for it: it has its answer already
        self.tag = nil;
        if (!open) return;
        if (failed) [s invalidateSessionWithErrorMessage:message.length ? message : @"That did not work"];
        else {
            if (message.length) s.alertMessage = message;
            [s invalidateSession];
        }
    });
}

- (void)tagReaderSessionDidBecomeActive:(NFCTagReaderSession*)session {}

- (void)tagReaderSession:(NFCTagReaderSession*)session didInvalidateWithError:(NSError*)error
{
    int code = kIOError;
    if ([error.domain isEqualToString:NFCErrorDomain]) {
        switch (error.code) {
            case NFCReaderSessionInvalidationErrorUserCanceled: code = kCancelled; break;
            case NFCReaderSessionInvalidationErrorSessionTimeout: code = kTimeout; break;
            case NFCReaderSessionInvalidationErrorSystemIsBusy: code = kBusy; break;
            case NFCReaderErrorSecurityViolation: code = kNoPermission; break; // the entitlement is missing
            case NFCReaderErrorUnsupportedFeature: code = kUnsupported; break;
            default: break;
        }
    }
    [self finish:code message:error.localizedDescription];
}

- (void)tagReaderSession:(NFCTagReaderSession*)session didDetectTags:(NSArray<__kindof id<NFCTag>>*)tags
{
    if (self.over) return;
    if (tags.count != 1) {
        session.alertMessage = @"More than one tag: hold only one to the phone";
        [self pollAgain];
        return;
    }
    id<NFCTag> tag = tags.firstObject;
    [session connectToTag:tag completionHandler:^(NSError* e) {
        if (self.over) return;
        if (e) [self pollAgain];
        else [self opened:tag];
    }];
}

- (void)pollAgain
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(500 * NSEC_PER_MSEC)), self.queue, ^{ if (!self.over) [self.session restartPolling]; });
}

- (id<NFCNDEFTag>)ndef:(id<NFCTag>)tag
{
    return [(NSObject*)tag conformsToProtocol:@protocol(NFCNDEFTag)] ? (id<NFCNDEFTag>)tag : nil;
}

- (void)opened:(id<NFCTag>)tag
{
    NSData* uid = nil;
    int kind = 0;
    BOOL pages = NO, always = NO; // always: told to the game also without NDEF
    if (tag.type == NFCTagTypeMiFare) {
        id<NFCMiFareTag> m = [tag asNFCMiFareTag];
        if (m.mifareFamily == NFCMiFarePlus) { [self refuse:@"MiFare,Plus"]; return; }
        uid = m.identifier;
        if (m.mifareFamily == NFCMiFareUltralight) { kind = 2; pages = YES; always = YES; }
        else if (m.mifareFamily == NFCMiFareDESFire) kind = 4;
    }
    else if (tag.type == NFCTagTypeISO15693) { uid = [tag asNFCISO15693Tag].identifier; kind = 5; always = YES; }
    else if (tag.type == NFCTagTypeISO7816Compatible) { uid = [tag asNFCISO7816Tag].identifier; kind = 4; }
    else { [self refuse:tag.type == NFCTagTypeFeliCa ? @"FeliCa" : @"other"]; return; }

    id<NFCNDEFTag> n = [self ndef:tag];
    if (!n) {
        if (always) [self found:tag uid:uid kind:kind pages:pages ndef:NO capacity:0 writable:NO];
        else [self refuse:[self techs:tag ndef:NO]];
        return;
    }
    [n queryNDEFStatusWithCompletionHandler:^(NFCNDEFStatus status, NSUInteger capacity, NSError* e) {
        if (self.over) return;
        BOOL has = !e && status != NFCNDEFStatusNotSupported;
        // Cards for payments, identity, doors and travel hold no NDEF: nothing is read from them and the game does not hear their id
        // Also told: Core NFC's own reason (a number), which says why another phone's message wasn't accepted
        if (!has && !always) { [self refuse:e ? [NSString stringWithFormat:@"%@,error %ld", [self techs:tag ndef:YES], (long)e.code] : [self techs:tag ndef:YES]]; return; }
        [self found:tag uid:uid kind:kind pages:pages ndef:has capacity:has ? capacity : 0 writable:has && status == NFCNDEFStatusReadWrite];
    }];
}

// The chip's kind as Core NFC names it: told also for a refused card, because it says nothing about its owner
- (NSString*)techs:(id<NFCTag>)tag ndef:(BOOL)ndef
{
    NSString* t = @"other";
    if (tag.type == NFCTagTypeISO7816Compatible) t = @"ISO7816";
    else if (tag.type == NFCTagTypeISO15693) t = @"ISO15693";
    else if (tag.type == NFCTagTypeMiFare) {
        NFCMiFareFamily f = [tag asNFCMiFareTag].mifareFamily;
        t = f == NFCMiFareDESFire ? @"MiFare,DESFire" : f == NFCMiFareUltralight ? @"MiFare,Ultralight" : f == NFCMiFarePlus ? @"MiFare,Plus" : @"MiFare";
    }
    return ndef ? [t stringByAppendingString:@",no NDEF"] : t;
}

- (void)refuse:(NSString*)techs
{
    emit(@{@"what": @"refused", @"techs": techs});
    [self pollAgain];
}

- (void)found:(id<NFCTag>)tag uid:(NSData*)uid kind:(int)kind pages:(BOOL)pages ndef:(BOOL)ndef capacity:(NSUInteger)capacity writable:(BOOL)writable
{
    self.tag = tag;
    self.tagNumber = ++g_tag_number;
    emit(@{@"what": @"tag", @"tag": @(self.tagNumber), @"uid": hex(uid), @"kind": @(kind), @"ndef": ndef ? @"ndef" : @"none", @"capacity": @(capacity),
        @"writable": @(writable), @"can_lock": @(writable), @"pages": @(pages), @"has_data": @NO, @"data": @"", @"error": @0, @"message": @""});
    [self watch:self.tagNumber];
}

- (void)watch:(NSInteger)number
{
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, int64_t(self.presence) * int64_t(NSEC_PER_MSEC)), self.queue, ^{
        if (self.over || !self.tag || self.tagNumber != number) return;
        if (self.tag.isAvailable) [self watch:number];
        else [self lose];
    });
}

- (void)lose
{
    if (!self.tag || self.over) return;
    self.tag = nil;
    emit(@{@"what": @"lost", @"tag": @(self.tagNumber)});
    [self.session restartPolling];
}

// ---------------------------------------------------------------------------------------------------------------- requests

- (void)answer:(int)number error:(int)error message:(NSString*)message data:(NSData*)data
{
    if (self.over) return;
    emit(@{@"what": @"answer", @"number": @(number), @"error": @(error), @"message": message ?: @"", @"data": data ? [data base64EncodedStringWithOptions:0] : @""});
}

- (void)answer:(int)number problem:(NSError*)e
{
    int code = kIOError;
    NSString* message = e.localizedDescription;
    if ([e.domain isEqualToString:NFCErrorDomain]) {
        switch (e.code) {
            case NFCReaderTransceiveErrorTagConnectionLost:
            case NFCReaderTransceiveErrorTagNotConnected:
            case NFCReaderTransceiveErrorRetryExceeded:
            case NFCReaderTransceiveErrorSessionInvalidated: code = kTagLost; break;
            case NFCNdefReaderSessionErrorTagNotWritable: code = kReadOnly; break;
            case NFCNdefReaderSessionErrorTagSizeTooSmall: code = kTooBig; break;
            case NFCNdefReaderSessionErrorZeroLengthMessage: [self answer:number error:kOk message:nil data:nil]; return; // prepared and empty
            default: break;
        }
    }
    if (code == kIOError && self.tag && !self.tag.isAvailable) code = kTagLost;
    [self answer:number error:code message:code == kTagLost ? kGone : message data:nil];
    if (code == kTagLost) [self lose];
}

- (void)request:(int)number op:(NSString*)op tag:(int)tag first:(int)first count:(int)count data:(NSData*)data
{
    dispatch_async(self.queue, ^{
        if (self.over) return;
        if (!self.tag || self.tagNumber != tag) { [self answer:number error:kTagLost message:kGone data:nil]; return; }
        const BOOL reading = [op isEqualToString:@"pages_read"], writing = [op isEqualToString:@"pages_write"];
        if (reading || writing) {
            id<NFCMiFareTag> m = self.tag.type == NFCTagTypeMiFare ? [self.tag asNFCMiFareTag] : nil;
            const NSInteger pages = writing ? NSInteger(data.length / 4) : count;
            if (!m || m.mifareFamily != NFCMiFareUltralight) [self answer:number error:kUnsupported message:@"this tag has no pages" data:nil];
            else if (first < 0 || pages < 1 || first + pages > 256 || (writing && (data.length % 4 != 0 || first < 2)))
                [self answer:number error:kInvalidArgument message:@"no such page" data:nil];
            else if (writing) [self write:number tag:m data:data first:first at:0];
            else [self read:number tag:m first:first count:count into:[NSMutableData data]];
            return;
        }
        id<NFCNDEFTag> n = [self ndef:self.tag];
        void (^done)(NSError*) = ^(NSError* e) {
            if (e) [self answer:number problem:e];
            else [self answer:number error:kOk message:nil data:nil];
        };
        if (!n) [self answer:number error:kUnsupported message:@"this tag can't do that" data:nil];
        else if ([op isEqualToString:@"read"]) {
            [n readNDEFWithCompletionHandler:^(NFCNDEFMessage* message, NSError* e) {
                if (e) [self answer:number problem:e];
                else [self answer:number error:kOk message:nil data:[self bytes:message]];
            }];
        }
        else if ([op isEqualToString:@"write"]) {
            NFCNDEFMessage* message = [NFCNDEFMessage ndefMessageWithData:data];
            if (message) [n writeNDEF:message completionHandler:done];
            else [self answer:number error:kInvalidArgument message:@"iOS can't read this message" data:nil];
        }
        else if ([op isEqualToString:@"lock"]) [n writeLockWithCompletionHandler:done];
        else [self answer:number error:kUnsupported message:@"unknown request" data:nil];
    });
}

// iOS has no way to ask a message for its bytes: written here as the script does it
- (NSData*)bytes:(NFCNDEFMessage*)message
{
    NSMutableData* out = [NSMutableData data];
    NSArray<NFCNDEFPayload*>* records = message.records;
    for (NSUInteger i = 0; i < records.count; i++) {
        NFCNDEFPayload* r = records[i];
        const NSUInteger size = r.payload.length;
        uint8_t head = uint8_t(r.typeNameFormat) & 7;
        if (i == 0) head |= 0x80;
        if (i == records.count - 1) head |= 0x40;
        if (size < 256) head |= 0x10;
        if (r.identifier.length) head |= 0x08;
        const uint8_t start[2] = {head, uint8_t(r.type.length)};
        const uint8_t length[4] = {uint8_t(size >> 24), uint8_t(size >> 16), uint8_t(size >> 8), uint8_t(size)};
        const uint8_t id_length = uint8_t(r.identifier.length);
        [out appendBytes:start length:2];
        if (size < 256) [out appendBytes:length + 3 length:1];
        else [out appendBytes:length length:4];
        if (id_length) [out appendBytes:&id_length length:1];
        if (r.type) [out appendData:r.type];
        if (id_length) [out appendData:r.identifier];
        if (r.payload) [out appendData:r.payload];
    }
    return out;
}

// READ (0x30) answers with 4 pages; after the last page of the chip comes page 0
- (void)read:(int)number tag:(id<NFCMiFareTag>)m first:(int)first count:(int)count into:(NSMutableData*)out
{
    const uint8_t command[2] = {0x30, uint8_t(first)};
    [m sendMiFareCommand:[NSData dataWithBytes:command length:2] completionHandler:^(NSData* answer, NSError* e) {
        if (self.over) return;
        if (e) { [self answer:number problem:e]; return; }
        const NSUInteger want = NSUInteger(MIN(4, count)) * 4;
        if (answer.length < want) { [self answer:number error:kProtected message:kRefusedPage data:nil]; return; }
        [out appendData:[answer subdataWithRange:NSMakeRange(0, want)]];
        if (count > 4) [self read:number tag:m first:first + 4 count:count - 4 into:out];
        else [self answer:number error:kOk message:nil data:out];
    }];
}

// WRITE (0xA2) takes one page and answers with one byte, 0x0A = done
- (void)write:(int)number tag:(id<NFCMiFareTag>)m data:(NSData*)data first:(int)first at:(NSUInteger)at
{
    if (at >= data.length) { [self answer:number error:kOk message:nil data:nil]; return; }
    const uint8_t head[2] = {0xA2, uint8_t(first + int(at / 4))};
    NSMutableData* command = [NSMutableData dataWithBytes:head length:2];
    [command appendData:[data subdataWithRange:NSMakeRange(at, 4)]];
    [m sendMiFareCommand:command completionHandler:^(NSData* answer, NSError* e) {
        if (self.over) return;
        if (e) { [self answer:number problem:e]; return; }
        if (answer.length && (static_cast<const uint8_t*>(answer.bytes)[0] & 15) != 0x0A) { [self answer:number error:kProtected message:kRefusedPage data:nil]; return; }
        [self write:number tag:m data:data first:first at:at + 4];
    }];
}

@end

// ---------------------------------------------------------------------------------------------------------------- the game

@implementation GMNFC
{
    GMNFCScan* _scan;
}

- (std::string)__nfc_sdk_info
{
    // Without the text in Info.plist iOS closes the game when a scan starts: say so instead
    const BOOL ready = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"NFCReaderUsageDescription"] != nil;
    const BOOL reader = NFCTagReaderSession.readingAvailable;
    NSString* why = !ready ? @"turn on the extension option \"Use NFC on iPhone\"" : !reader ? @"this device can't read NFC tags" : @"";
    return json(@{@"supported": @(ready), @"has_reader": @(reader), @"enabled": @(reader), @"backend": @"Core NFC", @"shows_sheet": @YES, @"needs_press": @NO,
        @"tells_lost": @YES, @"can_use_pages": @YES, @"can_make_read_only": @YES, @"can_verify": @YES, @"readers": @[], @"message": why});
}

- (void)__nfc_sdk_listen:(gm::wire::GMFunction)on_event
{
    std::lock_guard<std::mutex> lock(g_mutex);
    g_listener = on_event;
}

- (void)__nfc_sdk_start:(std::string_view)message sound:(bool)sound presence_ms:(std::int32_t)presence_ms
{
    _scan = [GMNFCScan new];
    [_scan startWithText:to_ns(message) presence:presence_ms];
}

- (void)__nfc_sdk_stop:(std::string_view)message failed:(bool)failed
{
    [_scan stopWithText:to_ns(message) failed:failed];
    _scan = nil;
}

- (void)__nfc_sdk_message:(std::string_view)message { _scan.session.alertMessage = to_ns(message); }

- (void)__nfc_sdk_request:(std::int32_t)number op:(std::string_view)op tag:(std::int32_t)tag first:(std::int32_t)first count:(std::int32_t)count data:(std::string_view)data format:(bool)format
{
    NSData* bytes = [[NSData alloc] initWithBase64EncodedString:to_ns(data) options:0] ?: [NSData data];
    [_scan request:number op:to_ns(op) tag:tag first:first count:count data:bytes];
}

- (std::string)__nfc_sdk_launch { return {}; }
- (bool)__nfc_sdk_open_settings { return false; }

- (void)__nfc_sdk_shutdown
{
    [_scan stopWithText:@"" failed:NO];
    _scan = nil;
    std::lock_guard<std::mutex> lock(g_mutex);
    g_listener.reset();
}

@end
