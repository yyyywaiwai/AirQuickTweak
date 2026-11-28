#import "../../Sources/AirQuickWiFiHelper/AQWiFiProtocol.h"
#include <cassert>
int main() { @autoreleasepool {
    NSDictionary *valid = @{@"ssid":@"DIRECT-テスト", @"password":@"temporary-key-123"};
    assert(AQWiFiValidRequest(valid));
    for (NSArray *entry in @[@[@2412,@1,@10], @[@2447,@8,@10], @[@2484,@14,@10],
                              @[@5180,@36,@18], @[@5220,@44,@18]]) {
        NSDictionary *channel = AQWiFiScanChannel([entry[0] integerValue]);
        assert([channel[@"CHANNEL"] isEqual:entry[1]] && [channel[@"CHANNEL_FLAGS"] isEqual:entry[2]]);
        NSMutableDictionary *request = [valid mutableCopy]; request[@"frequency"] = entry[0];
        assert(AQWiFiValidRequest(request));
    }
    NSMutableDictionary *hinted = [valid mutableCopy]; hinted[@"frequency"] = @0;
    assert(AQWiFiValidRequest(hinted) && !AQWiFiScanChannel(0));
    for (id badFrequency in @[@-1, @YES, @2412.5, @"2412", @2413, @5955, NSNull.null]) {
        hinted[@"frequency"] = badFrequency; assert(!AQWiFiValidRequest(hinted));
    }
    hinted[@"frequency"] = @5180;
    hinted[@"extra"] = @1; assert(!AQWiFiValidRequest(hinted)); [hinted removeObjectForKey:@"extra"];
    for (NSDictionary *bad in @[@{}, @{@"ssid":@"x"}, @{@"ssid":@"x", @"password":@123},
        @{@"ssid":@"", @"password":@"12345678"}, @{@"ssid":@"x\n", @"password":@"12345678"},
        @{@"ssid":@"x", @"password":@"1234567"}, @{@"ssid":@"x", @"password":@"パスワード1234"},
        @{@"ssid":[@"あ" stringByPaddingToLength:12 withString:@"あ" startingAtIndex:0], @"password":@"12345678"},
        @{@"ssid":@"x", @"password":@"12345678", @"path":@"/tmp/untrusted"}]) assert(!AQWiFiValidRequest(bad));
    NSString *sender = @"/System/Library/PrivateFrameworks/Sharing.framework/PlugIns/AirDrop.appex/AirDrop";
    assert(AQWiFiAllowedClient(501, sender) && AQWiFiAllowedClient(501, @"/usr/libexec/sharingd"));
    assert(!AQWiFiAllowedClient(0, sender) && !AQWiFiAllowedClient(502, sender));
    assert(!AQWiFiAllowedClient(501, @"/var/jb/usr/bin/AirDrop") && !AQWiFiAllowedClient(501, @"/tmp/sharingd"));
    int fds[2]; assert(!socketpair(AF_UNIX, SOCK_STREAM, 0, fds));
    assert(AQWiFiLeaseAlive(fds[0]));
    assert(AQWiFiWritePacket(fds[1], valid));
    assert([AQWiFiReadPacket(fds[0]) isEqual:valid]);
    assert(AQWiFiWritePacket(fds[1], hinted));
    NSDictionary *roundTrip = AQWiFiReadPacket(fds[0]);
    assert([roundTrip isEqual:hinted] && AQWiFiValidRequest(roundTrip));
    assert(AQWiFiLeaseAlive(fds[0]));
    uint32_t oversized = htonl(2049); assert(AQWiFiWrite(fds[1], &oversized, sizeof(oversized)));
    assert(!AQWiFiReadPacket(fds[0]));
    close(fds[1]); assert(!AQWiFiLeaseAlive(fds[0]) && !AQWiFiReadPacket(fds[0])); close(fds[0]);
    assert(!socketpair(AF_UNIX, SOCK_STREAM, 0, fds));
    uint32_t length = htonl(8); AQWiFiWrite(fds[1], &length, sizeof(length));
    AQWiFiWrite(fds[1], "{bad", 4); shutdown(fds[1], SHUT_WR);
    assert(!AQWiFiReadPacket(fds[0])); close(fds[0]); close(fds[1]);
    puts("PASS Wi-Fi helper request bounds, Unicode, immutable schema, peer identity, framing and socket lease cancellation");
} return 0; }
