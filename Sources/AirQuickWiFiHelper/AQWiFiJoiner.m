#import "AQWiFiJoiner.h"
#import "AQWiFiProtocol.h"
#import <dlfcn.h>
#include <signal.h>
extern volatile sig_atomic_t AQWiFiStopping;

typedef void (*AQScanCallback)(CFTypeRef, CFArrayRef, int, const void *);
typedef void (*AQAssociateCallback)(CFTypeRef, CFTypeRef, CFDictionaryRef, int, const void *);
@interface AQWiFiScan : NSObject
@property(nonatomic, copy) NSString *ssid;
@property(nonatomic, strong) id network;
@property(nonatomic) BOOL done;
@property(nonatomic) int error;
@end
@implementation AQWiFiScan @end
static CFStringRef (*AQSSID)(CFTypeRef);
static void AQScanDone(CFTypeRef device, CFArrayRef results, int error, const void *context) {
    AQWiFiScan *operation = CFBridgingRelease(context);
    if (!error && results) for (id network in (__bridge NSArray *)results) {
        if ([(__bridge NSString *)AQSSID((__bridge CFTypeRef)network) isEqual:operation.ssid]) {
            operation.network = network; break;
        }
    }
    operation.error = error; operation.done = YES;
}
static void AQAssociateDone(CFTypeRef device, CFTypeRef network, CFDictionaryRef info, int error, const void *context) {}

@implementation AQWiFiJoiner {
    void *_library;
    CFTypeRef _manager, _device, _previous, _temporary;
    CFTypeRef (*_current)(CFTypeRef);
    int (*_scan)(CFTypeRef, CFDictionaryRef, AQScanCallback, const void *);
    int (*_associate)(CFTypeRef, CFTypeRef, AQAssociateCallback, CFDictionaryRef);
    void (*_cancel)(CFTypeRef);
    int (*_disassociate)(CFTypeRef);
    Boolean (*_isWPA)(CFTypeRef);
    void (*_setPassword)(CFTypeRef, CFStringRef);
    void (*_add)(CFTypeRef, CFTypeRef);
    void (*_remove)(CFTypeRef, CFTypeRef);
    void (*_unschedule)(CFTypeRef);
    BOOL _added;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _library = dlopen("/System/Library/PrivateFrameworks/MobileWiFi.framework/MobileWiFi", RTLD_NOW);
    if (!_library) return nil;
#define AQ_LOAD(field, symbol) field = dlsym(_library, symbol); if (!field) return nil
    CFTypeRef (*create)(CFAllocatorRef, int); CFArrayRef (*devices)(CFTypeRef);
    void (*schedule)(CFTypeRef, CFRunLoopRef, CFStringRef);
    AQ_LOAD(create, "WiFiManagerClientCreate"); AQ_LOAD(devices, "WiFiManagerClientCopyDevices");
    AQ_LOAD(schedule, "WiFiManagerClientScheduleWithRunLoop"); AQ_LOAD(_unschedule, "WiFiManagerClientUnscheduleFromRunLoop");
    AQ_LOAD(AQSSID, "WiFiNetworkGetSSID"); AQ_LOAD(_current, "WiFiDeviceClientCopyCurrentNetwork");
    AQ_LOAD(_scan, "WiFiDeviceClientScanAsync"); AQ_LOAD(_associate, "WiFiDeviceClientAssociateAsync");
    AQ_LOAD(_cancel, "WiFiDeviceClientAssociateCancel"); AQ_LOAD(_disassociate, "WiFiDeviceClientDisassociate");
    AQ_LOAD(_setPassword, "WiFiNetworkSetPassword"); AQ_LOAD(_isWPA, "WiFiNetworkIsWPA");
    AQ_LOAD(_add, "WiFiManagerClientAddNetwork"); AQ_LOAD(_remove, "WiFiManagerClientRemoveNetwork");
#undef AQ_LOAD
    _manager = create(kCFAllocatorDefault, 0); if (!_manager) return nil;
    schedule(_manager, CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    CFArrayRef array = devices(_manager);
    if (array && CFArrayGetCount(array)) _device = CFRetain(CFArrayGetValueAtIndex(array, 0));
    if (array) CFRelease(array);
    return _device ? self : nil;
}
- (BOOL)isOn:(CFTypeRef)network {
    CFTypeRef current = _current(_device);
    BOOL matches = network && current && AQSSID(network) && AQSSID(current) && CFEqual(AQSSID(network), AQSSID(current));
    if (current) CFRelease(current);
    return matches;
}
- (BOOL)join:(NSDictionary *)request lease:(int)fd {
    if (_temporary || !AQWiFiValidRequest(request) || !AQWiFiLeaseAlive(fd)) return NO;
    NSDictionary *channel = AQWiFiScanChannel([request[@"frequency"] integerValue]);
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:15];
    AQWiFiScan *scan = nil;
    NSUInteger attempts = 0;
    do {
        // Keep the same AP alive while it starts; a miss is not an upgrade failure yet.
        scan = [AQWiFiScan new]; scan.ssid = request[@"ssid"];
        NSMutableDictionary *parameters = [@{@"SCAN_TYPE": @1, @"SCAN_MAXAGE": @2,
            @"SCAN_MERGE": @1, @"SCAN_NUM_SCANS": @1} mutableCopy];
        ++attempts;
        BOOL targeted = channel && attempts % 3 != 0;
        if (targeted) parameters[@"SCAN_CHANNELS"] = @[channel];
        const void *context = CFBridgingRetain(scan);
        int result = _scan(_device, (__bridge CFDictionaryRef)parameters, AQScanDone, context);
        if (result) { (void)CFBridgingRelease(context); scan.error = result; scan.done = YES; }
        while (!scan.done && end.timeIntervalSinceNow > 0 && AQWiFiLeaseAlive(fd) && !AQWiFiStopping)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, .1, false);
        NSLog(@"AirQuickWiFi: scan targeted=%d done=%d found=%d error=%d", targeted, scan.done, scan.network != nil, scan.error);
        if (scan.network) break;
        if (!scan.done) break;
        if (end.timeIntervalSinceNow > 0 && AQWiFiLeaseAlive(fd) && !AQWiFiStopping) usleep(100000);
    } while (end.timeIntervalSinceNow > 0 && AQWiFiLeaseAlive(fd) && !AQWiFiStopping);
    if (!scan.network || !AQWiFiLeaseAlive(fd) || AQWiFiStopping) return NO;
    if (!_isWPA((__bridge CFTypeRef)scan.network)) { NSLog(@"AirQuickWiFi: secured AP required"); return NO; }
    _temporary = CFRetain((__bridge CFTypeRef)scan.network);
    _previous = _current(_device);
    if ([self isOn:_temporary]) return YES;
    CFArrayRef (*known)(CFTypeRef) = dlsym(_library, "WiFiManagerClientCopyNetworks");
    CFArrayRef networks = known ? known(_manager) : NULL;
    BOOL exists = !known || !networks;
    for (id network in (__bridge NSArray *)networks)
        if (AQSSID((__bridge CFTypeRef)network) && CFEqual(AQSSID((__bridge CFTypeRef)network), AQSSID(_temporary))) exists = YES;
    if (networks) CFRelease(networks);
    // A peer must never overwrite or remove a user's existing network or credential.
    if (exists) { NSLog(@"AirQuickWiFi: refusing existing saved network"); return NO; }
    _added = YES; _add(_manager, _temporary);
    _setPassword(_temporary, (__bridge CFStringRef)request[@"password"]);
    int associateResult = _associate(_device, _temporary, AQAssociateDone, NULL);
    NSLog(@"AirQuickWiFi: associate started=%d", associateResult == 0);
    if (associateResult) return NO;
    end = [NSDate dateWithTimeIntervalSinceNow:25];
    while (end.timeIntervalSinceNow > 0 && AQWiFiLeaseAlive(fd) && !AQWiFiStopping) {
        if ([self isOn:_temporary]) return YES;
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .1, false);
    }
    _cancel(_device);
    return NO;
}
- (void)restore {
    if (!_device) return;
    _cancel(_device);
    if (_added) {
        if (_previous && [self isOn:_temporary]) {
            _associate(_device, _previous, AQAssociateDone, NULL);
            NSDate *end = [NSDate dateWithTimeIntervalSinceNow:15];
            while (![self isOn:_previous] && end.timeIntervalSinceNow > 0)
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, .1, false);
        }
        if (!_previous && [self isOn:_temporary]) _disassociate(_device);
        NSLog(@"AirQuickWiFi: prior network restored=%d", _previous ? [self isOn:_previous] : 1);
        _setPassword(_temporary, CFSTR("")); _remove(_manager, _temporary);
    }
    if (_previous) CFRelease(_previous); if (_temporary) CFRelease(_temporary);
    _previous = _temporary = NULL; _added = NO;
}
- (void)dealloc {
    [self restore];
    if (_device) CFRelease(_device);
    if (_manager) { if (_unschedule) _unschedule(_manager); CFRelease(_manager); }
    if (_library) dlclose(_library);
}
@end
