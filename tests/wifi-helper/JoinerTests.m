#import <Foundation/Foundation.h>
#include <signal.h>
#include <sys/socket.h>
#include <unistd.h>
#include <dlfcn.h>

volatile sig_atomic_t AQWiFiStopping;
static id current, target, original;
static NSArray *saved;
static BOOL secured;
static int scans, additions, removals, disassociations;
static int misses, scanErrors, fullScanMisses, cancelPeer = -1;
static BOOL fullScanOnly, deferScan;
static NSMutableArray *scanParameters;
static void (*pendingScan)(CFTypeRef, CFArrayRef, int, const void *);
static const void *pendingContext;
static void *AQOpen(const char *, int) { return (void *)1; }
static int AQClose(void *) { return 0; }
static CFTypeRef Create(CFAllocatorRef, int) { return CFBridgingRetain(@"manager"); }
static CFArrayRef Devices(CFTypeRef) { return (CFArrayRef)CFBridgingRetain(@[@"device"]); }
static void Schedule(CFTypeRef, CFRunLoopRef, CFStringRef) {}
static void Unschedule(CFTypeRef) {}
static CFStringRef SSID(CFTypeRef network) { return (__bridge CFStringRef)((__bridge NSDictionary *)network)[@"ssid"]; }
static CFTypeRef Current(CFTypeRef) { return CFBridgingRetain(current); }
static int Scan(CFTypeRef device, CFDictionaryRef parameters, void (*callback)(CFTypeRef, CFArrayRef, int, const void *), const void *context) {
    scans++; [scanParameters addObject:(__bridge NSDictionary *)parameters];
    if (cancelPeer >= 0) { close(cancelPeer); cancelPeer = -1; }
    if (deferScan) { pendingScan = callback; pendingContext = context; return 0; }
    if (scanErrors) { scanErrors--; return -1; }
    BOOL empty = misses > 0 || (fullScanOnly && CFDictionaryContainsKey(parameters, CFSTR("SCAN_CHANNELS")));
    if (!CFDictionaryContainsKey(parameters, CFSTR("SCAN_CHANNELS")) && fullScanMisses) { fullScanMisses--; empty = YES; }
    if (misses) misses--;
    callback(device, (__bridge CFArrayRef)(empty ? @[] : @[target]), 0, context); return 0;
}
static int Associate(CFTypeRef, CFTypeRef network, void *, CFDictionaryRef) { current = (__bridge id)network; return 0; }
static void Cancel(CFTypeRef) {}
static int Disassociate(CFTypeRef) { disassociations++; current = nil; return 0; }
static Boolean IsWPA(CFTypeRef) { return secured; }
static void Password(CFTypeRef, CFStringRef) {}
static void Add(CFTypeRef, CFTypeRef) { additions++; }
static void Remove(CFTypeRef, CFTypeRef) { removals++; }
static CFArrayRef Networks(CFTypeRef) { return (CFArrayRef)CFBridgingRetain(saved); }
static void *AQSymbol(void *, const char *symbol) {
#define SYMBOL(name, function) if (!strcmp(symbol, name)) return (void *)function
    SYMBOL("WiFiManagerClientCreate", Create); SYMBOL("WiFiManagerClientCopyDevices", Devices);
    SYMBOL("WiFiManagerClientScheduleWithRunLoop", Schedule); SYMBOL("WiFiManagerClientUnscheduleFromRunLoop", Unschedule);
    SYMBOL("WiFiNetworkGetSSID", SSID); SYMBOL("WiFiDeviceClientCopyCurrentNetwork", Current);
    SYMBOL("WiFiDeviceClientScanAsync", Scan); SYMBOL("WiFiDeviceClientAssociateAsync", Associate);
    SYMBOL("WiFiDeviceClientAssociateCancel", Cancel); SYMBOL("WiFiDeviceClientDisassociate", Disassociate);
    SYMBOL("WiFiNetworkSetPassword", Password); SYMBOL("WiFiNetworkIsWPA", IsWPA);
    SYMBOL("WiFiManagerClientAddNetwork", Add); SYMBOL("WiFiManagerClientRemoveNetwork", Remove);
    SYMBOL("WiFiManagerClientCopyNetworks", Networks);
#undef SYMBOL
    return NULL;
}
#define dlopen AQOpen
#define dlsym AQSymbol
#define dlclose AQClose
#import "../../Sources/AirQuickWiFiHelper/AQWiFiJoiner.m"
#undef dlopen
#undef dlsym
#undef dlclose

int main(void) { @autoreleasepool {
    original = @{@"ssid": @"original"}; target = @{@"ssid": @"peer"}; saved = @[];
    NSDictionary *request = @{@"ssid": @"peer", @"password": @"fixture-key"};
    int lease[2]; NSCAssert(!socketpair(AF_UNIX, SOCK_STREAM, 0, lease), @"lease");
    AQWiFiJoiner *joiner = [AQWiFiJoiner new]; NSCAssert(joiner, @"all required APIs loaded");
    current = original; secured = NO;
    NSCAssert(![joiner join:request lease:lease[0]] && additions == 0 && current == original, @"open AP rejected");
    [joiner restore];
    secured = YES; saved = @[target];
    NSCAssert(![joiner join:request lease:lease[0]] && additions == 0, @"saved credentials never overwritten");
    [joiner restore]; NSCAssert(current == original && removals == 0, @"saved network never removed");
    saved = @[];
    NSCAssert([joiner join:request lease:lease[0]] && current == target, @"secured temporary AP joined");
    [joiner restore]; NSCAssert(current == original && additions == 1 && removals == 1, @"original AP restored, only own config removed");
    current = nil;
    NSCAssert([joiner join:request lease:lease[0]], @"join without prior AP");
    [joiner restore]; NSCAssert(!current && disassociations == 1 && removals == 2, @"no prior AP returns to disconnected state");
    current = target;
    NSCAssert([joiner join:request lease:lease[0]], @"already on target");
    [joiner restore]; NSCAssert(current == target && additions == 2 && removals == 2, @"preexisting active network untouched");
    current = original;
    NSDictionary *hinted = @{@"ssid": @"peer", @"password": @"fixture-key", @"frequency": @5180};
    scanParameters = [NSMutableArray new]; misses = 1;
    NSCAssert([joiner join:hinted lease:lease[0]] && scanParameters.count == 2, @"AP startup miss retries same AP");
    for (NSDictionary *parameters in scanParameters)
        NSCAssert(([parameters[@"SCAN_CHANNELS"] isEqual:@[@{@"CHANNEL":@36,@"CHANNEL_FLAGS":@18}]]), @"peer channel forwarded");
    [joiner restore]; NSCAssert(current == original, @"retry restores original AP");
    [scanParameters removeAllObjects]; fullScanOnly = YES;
    NSCAssert([joiner join:hinted lease:lease[0]] && scanParameters.count == 3 && !scanParameters[2][@"SCAN_CHANNELS"], @"stale hint falls back to full scan");
    fullScanOnly = NO; [joiner restore];
    [scanParameters removeAllObjects]; fullScanOnly = YES; fullScanMisses = 1;
    NSCAssert([joiner join:hinted lease:lease[0]] && scanParameters.count == 6 && !scanParameters[5][@"SCAN_CHANNELS"], @"stale hint with slow AP repeats full scan fallback");
    fullScanOnly = NO; [joiner restore];
    [scanParameters removeAllObjects]; scanErrors = 1;
    NSCAssert([joiner join:hinted lease:lease[0]] && scanParameters.count == 2, @"transient scan error retries");
    [joiner restore];
    [scanParameters removeAllObjects]; misses = 1; cancelPeer = lease[1];
    NSCAssert(![joiner join:hinted lease:lease[0]] && scanParameters.count == 1, @"cancellation aborts retries");
    [joiner restore]; close(lease[0]);
    NSCAssert(!socketpair(AF_UNIX, SOCK_STREAM, 0, lease), @"new lease");
    deferScan = YES; cancelPeer = lease[1];
    NSCAssert(![joiner join:hinted lease:lease[0]], @"cancel pending scan");
    pendingScan((__bridge CFTypeRef)@"device", (__bridge CFArrayRef)@[target], 0, pendingContext);
    deferScan = NO; [joiner restore]; close(lease[0]);
    NSCAssert(!socketpair(AF_UNIX, SOCK_STREAM, 0, lease), @"independent next lease");
    NSCAssert([joiner join:hinted lease:lease[0]], @"late prior callback leaves next join usable");
    [joiner restore];
    deferScan = YES;
    NSTimer *wake = [NSTimer scheduledTimerWithTimeInterval:60 repeats:NO block:^(NSTimer *timer) {}];
    NSDate *started = NSDate.date;
    NSCAssert(![joiner join:hinted lease:lease[0]], @"silent scan times out");
    NSTimeInterval elapsed = -started.timeIntervalSinceNow;
    NSCAssert(elapsed >= 14.8 && elapsed < 18, @"one 15-second deadline bounds discovery");
    [wake invalidate];
    pendingScan((__bridge CFTypeRef)@"device", (__bridge CFArrayRef)@[target], 0, pendingContext);
    deferScan = NO; [joiner restore];
    close(lease[1]); int before = scans;
    NSCAssert(![joiner join:request lease:lease[0]] && scans == before, @"dead lease never joins");
    [joiner restore]; close(lease[0]);
    puts("PASS actual Wi-Fi joiner: channel hint, AP startup/error retry, full scan fallback, saved credential protection, restoration and late/cancelled lease (mock MobileWiFi)");
} return 0; }
