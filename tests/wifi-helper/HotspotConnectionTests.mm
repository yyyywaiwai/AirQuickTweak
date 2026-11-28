#import "../../Sources/AirQuickTweak/AQHotspotConnection.mm"
#include <cassert>
#include <fcntl.h>

static void PostUnrelatedTerminals(void) {
    for (NSString *state in @[@"finished", @"failed", @"cancelled"])
        [NSNotificationCenter.defaultCenter postNotificationName:@"AQTransferChanged" object:nil
            userInfo:@{@"id": @"other-transfer", @"direction": @"outgoing", @"state": state}];
}

static void PostTransportEnd(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:@"AQP2PTransferEnded" object:[NSObject new]
        userInfo:@{@"id": @"active-transfer"}];
}

int main(void) { @autoreleasepool {
    AQHotspotConnection *idle = [AQHotspotConnection new];
    PostUnrelatedTerminals();
    assert(![[idle valueForKey:@"closed"] boolValue]);
    PostTransportEnd();
    assert([[idle valueForKey:@"closed"] boolValue]);
    [idle close]; [idle close];

    // Inject only the helper lease; production notification and close code stays real.
    for (NSNumber *connecting in @[@NO, @YES]) {
        int fds[2]; assert(!socketpair(AF_UNIX, SOCK_STREAM, 0, fds));
        AQHotspotConnection *lease = [AQHotspotConnection new];
        [lease setValue:@(fds[0]) forKey:@"fd"];
        [lease setValue:connecting forKey:@"connecting"];
        PostUnrelatedTerminals();
        assert(![[lease valueForKey:@"closed"] boolValue]);
        assert(AQWiFiLeaseAlive(fds[0]) && AQWiFiLeaseAlive(fds[1]));
        PostTransportEnd();
        assert([[lease valueForKey:@"closed"] boolValue]);
        char byte; assert(recv(fds[1], &byte, 1, MSG_DONTWAIT) == 0);
        if (connecting.boolValue) {
            assert(fcntl(fds[0], F_GETFD) >= 0); // Pending connect retains ownership until it unwinds.
            [lease setValue:@NO forKey:@"connecting"];
        }
        [lease close]; [lease close];
        assert([[lease valueForKey:@"fd"] intValue] == -1);
        assert(fcntl(fds[0], F_GETFD) == -1 && errno == EBADF);
        close(fds[1]);
    }

    AQHotspotConnection *next = [AQHotspotConnection new];
    PostUnrelatedTerminals();
    assert(![[next valueForKey:@"closed"] boolValue]);
    [next close];
    puts("PASS actual hotspot lease: unrelated UI terminals ignored, transport end closes idle/active/pending leases, idempotent cleanup");
} return 0; }
