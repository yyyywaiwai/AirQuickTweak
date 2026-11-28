#import <Foundation/Foundation.h>
#include <arpa/inet.h>
#include <errno.h>
#include <sys/socket.h>
#include <unistd.h>

static inline NSDictionary *AQWiFiScanChannel(NSInteger frequency) {
    NSInteger channel = 0, flags = 0;
    if (frequency >= 2412 && frequency <= 2472 && (frequency - 2407) % 5 == 0) {
        channel = (frequency - 2407) / 5; flags = 0x0a;
    } else if (frequency == 2484) { channel = 14; flags = 0x0a; }
    else if (frequency >= 5005 && frequency <= 5885 && frequency % 5 == 0) {
        channel = (frequency - 5000) / 5; flags = 0x12;
    }
    return channel ? @{@"CHANNEL": @(channel), @"CHANNEL_FLAGS": @(flags)} : nil;
}

static inline BOOL AQWiFiValidRequest(NSDictionary *request) {
    if (![request isKindOfClass:NSDictionary.class] || (request.count != 2 && request.count != 3)) return NO;
    NSNumber *frequency = request[@"frequency"];
    if (request.count == 3 && (![frequency isKindOfClass:NSNumber.class] ||
        CFGetTypeID((__bridge CFTypeRef)frequency) == CFBooleanGetTypeID() ||
        CFNumberIsFloatType((__bridge CFNumberRef)frequency) ||
        (frequency.integerValue != 0 && !AQWiFiScanChannel(frequency.integerValue)))) return NO;
    NSString *ssid = request[@"ssid"], *password = request[@"password"];
    if (![ssid isKindOfClass:NSString.class] || ![password isKindOfClass:NSString.class]) return NO;
    NSData *name = [ssid dataUsingEncoding:NSUTF8StringEncoding], *key = [password dataUsingEncoding:NSUTF8StringEncoding];
    return name.length > 0 && name.length <= 32 && key.length >= 8 && key.length <= 63 &&
        [password canBeConvertedToEncoding:NSASCIIStringEncoding] &&
        [ssid rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound &&
        [password rangeOfCharacterFromSet:NSCharacterSet.controlCharacterSet].location == NSNotFound;
}
static inline BOOL AQWiFiRead(int fd, void *bytes, size_t size) {
    while (size) { ssize_t n = recv(fd, bytes, size, 0); if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO; bytes = (char *)bytes + n; size -= n; }
    return YES;
}
static inline BOOL AQWiFiWrite(int fd, const void *bytes, size_t size) {
    while (size) { ssize_t n = send(fd, bytes, size, 0); if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO; bytes = (const char *)bytes + n; size -= n; }
    return YES;
}
static inline NSDictionary *AQWiFiReadPacket(int fd) {
    uint32_t length;
    if (!AQWiFiRead(fd, &length, sizeof(length))) return nil;
    length = ntohl(length); if (!length || length > 2048) return nil;
    NSMutableData *data = [NSMutableData dataWithLength:length];
    if (!AQWiFiRead(fd, data.mutableBytes, data.length)) return nil;
    id value = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}
static inline BOOL AQWiFiWritePacket(int fd, NSDictionary *value) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:value options:0 error:nil];
    if (!data.length || data.length > 2048) return NO;
    uint32_t length = htonl((uint32_t)data.length);
    return AQWiFiWrite(fd, &length, sizeof(length)) && AQWiFiWrite(fd, data.bytes, data.length);
}
static inline BOOL AQWiFiLeaseAlive(int fd) {
    char byte; ssize_t n = recv(fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT);
    return n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR);
}
static inline BOOL AQWiFiAllowedClient(uid_t uid, NSString *path) {
    return uid == 501 && ([path isEqual:@"/usr/libexec/sharingd"] ||
        [path isEqual:@"/System/Library/PrivateFrameworks/Sharing.framework/PlugIns/AirDrop.appex/AirDrop"]);
}
