#import <Foundation/Foundation.h>
#import "../AirQuickWiFiHelper/AQWiFiProtocol.h"
#include <sys/stat.h>
#include <sys/un.h>

@interface AQHotspotConnection : NSObject
+ (BOOL)isAvailable;
- (BOOL)connectToSSID:(NSString *)ssid password:(NSString *)password frequency:(NSInteger)frequency;
- (void)close;
@end
@implementation AQHotspotConnection {
    int _fd;
    BOOL _connecting, _closed;
    id _observation;
}
+ (NSString *)socketPath {
    NSString *home = NSHomeDirectory();
    if ([home hasPrefix:@"/private/"]) home = [home substringFromIndex:8];
    if ([NSProcessInfo.processInfo.processName isEqual:@"sharingd"]) return @"/var/mobile/Library/Caches/aqw";
    return [home stringByAppendingPathComponent:@"tmp/aqw"];
}
+ (BOOL)isAvailable {
    struct stat st;
    return !lstat(self.socketPath.fileSystemRepresentation, &st) && S_ISSOCK(st.st_mode) && st.st_uid == 0;
}
- (instancetype)init {
    if ((self = [super init])) {
        _fd = -1;
        __weak AQHotspotConnection *weakSelf = self;
        _observation = [NSNotificationCenter.defaultCenter addObserverForName:@"AQP2PTransferEnded" object:nil queue:nil usingBlock:^(NSNotification * __unused note) {
            [weakSelf close];
        }];
    }
    return self;
}
- (BOOL)connectToSSID:(NSString *)ssid password:(NSString *)password frequency:(NSInteger)frequency {
    NSDictionary *request = @{@"ssid": ssid ?: @"", @"password": password ?: @"", @"frequency": @(MAX(0, frequency))};
    if (!AQWiFiValidRequest(request) || !self.class.isAvailable) return NO;
    struct sockaddr_un address = {.sun_len = sizeof(address), .sun_family = AF_UNIX};
    if (![self.class.socketPath getFileSystemRepresentation:address.sun_path maxLength:sizeof(address.sun_path)]) return NO;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0); if (fd < 0) return NO;
    int yes = 1; setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof(yes));
    struct timeval timeout = {45, 0};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
    @synchronized (self) { if (_closed || _fd != -1) { close(fd); return NO; } _fd = fd; _connecting = YES; }
    BOOL ok = !connect(fd, (struct sockaddr *)&address, sizeof(address));
    uid_t uid = -1; gid_t gid;
    // Only root can own the helper; never send the peer's key to an impersonating mobile process.
    ok = ok && !getpeereid(fd, &uid, &gid) && uid == 0;
    ok = ok && AQWiFiWritePacket(fd, request) && [AQWiFiReadPacket(fd)[@"ok"] isEqual:@YES];
    @synchronized (self) {
        _connecting = NO;
        if (!ok || _closed) { NSLog(@"AirQuick: hotspot helper joined=0 error=%d", errno); close(fd); _fd = -1; return NO; }
    }
    NSLog(@"AirQuick: hotspot helper joined=1");
    return YES;
}
- (void)close {
    @synchronized (self) {
        _closed = YES;
        if (_fd >= 0) { shutdown(_fd, SHUT_RDWR); if (!_connecting) { close(_fd); _fd = -1; } }
    }
}
- (void)dealloc {
    [self close];
    if (_observation) [NSNotificationCenter.defaultCenter removeObserver:_observation];
}
@end
