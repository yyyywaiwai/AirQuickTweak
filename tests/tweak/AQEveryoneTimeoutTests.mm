#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <objc/runtime.h>
#include <assert.h>

static id preference;
static BOOL synchronize = YES;
static Boolean AQFixtureSynchronize(CFStringRef domain) {
    assert(CFEqual(domain, CFSTR("com.yyyywaiwai.airquick")));
    return synchronize;
}
static CFPropertyListRef AQFixtureCopyValue(CFStringRef key, CFStringRef domain) {
    assert(CFEqual(domain, CFSTR("com.yyyywaiwai.airquick")));
    assert(CFEqual(key, CFSTR("DisableEveryoneTimeout")));
    return preference ? CFRetain((__bridge CFTypeRef)preference) : NULL;
}
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(cls, selector);
    *original = method_setImplementation(method, replacement);
}
#define CFPreferencesAppSynchronize AQFixtureSynchronize
#define CFPreferencesCopyAppValue AQFixtureCopyValue
#define AQ_EVERYONE_TIMEOUT_TEST 1
#import "AQEveryoneTimeout.inc"

@interface AQTimeoutMonitor : NSObject
@property(nonatomic, copy) NSString *mode, *storedMode;
@property(nonatomic) BOOL timer;
@property(nonatomic) double now, deadline;
@property(nonatomic) NSUInteger expirations, schedules, cancellations;
+ (instancetype)sharedMonitor;
- (void)_expireEveryoneModeAndOnlySetDefault:(BOOL)onlySetDefault;
- (void)_cancelCheckForEveryoneModeExpiry;
- (void)_scheduleCheckForEveryoneModeExpiry;
- (void)setDiscoverableMode:(NSString *)mode;
- (void)fireTimer;
@end
@implementation AQTimeoutMonitor
+ (instancetype)sharedMonitor { static AQTimeoutMonitor *monitor = [self new]; return monitor; }
- (void)_expireEveryoneModeAndOnlySetDefault:(BOOL)onlySetDefault {
    self.expirations++;
    self.storedMode = @"Contacts Only";
    if (!onlySetDefault) self.mode = self.storedMode;
    [self _cancelCheckForEveryoneModeExpiry];
}
- (void)_cancelCheckForEveryoneModeExpiry { self.cancellations++; self.timer = NO; }
- (void)_scheduleCheckForEveryoneModeExpiry {
    self.schedules++;
    if ([self.mode isEqual:@"Everyone"] && !self.timer) self.timer = YES;
}
- (void)setDiscoverableMode:(NSString *)mode { self.mode = mode; self.storedMode = mode; }
- (void)fireTimer {
    assert(self.timer && self.now >= self.deadline);
    [self _expireEveryoneModeAndOnlySetDefault:NO];
}
@end

static NSUInteger unsupportedCalls;
static id AQUnsupportedShared(id self, SEL command) { return nil; }
static void AQUnsupportedExpire(id self, SEL command, id wrongArgument) { unsupportedCalls++; }
static void AQUnsupportedTimer(id self, SEL command) {}

int main(void) { @autoreleasepool {
    assert(!AQReadEveryoneTimeoutPreference());
    for (id malformed in @[@1, @0, @"true", @[], @{}]) {
        preference = malformed; assert(!AQReadEveryoneTimeoutPreference());
    }
    preference = @YES; assert(AQReadEveryoneTimeoutPreference());
    preference = @NO; assert(!AQReadEveryoneTimeoutPreference());
    preference = @YES; synchronize = NO; assert(!AQReadEveryoneTimeoutPreference());

    assert(!AQInstallEveryoneTimeoutHook(Nil));
    Class unsupported = objc_allocateClassPair(NSObject.class, "AQUnsupportedTimeoutMonitor", 0);
    assert(class_addMethod(object_getClass(unsupported), @selector(sharedMonitor), (IMP)AQUnsupportedShared, "@@:"));
    assert(class_addMethod(unsupported, @selector(_expireEveryoneModeAndOnlySetDefault:), (IMP)AQUnsupportedExpire, "v@:@"));
    assert(class_addMethod(unsupported, @selector(_cancelCheckForEveryoneModeExpiry), (IMP)AQUnsupportedTimer, "v@:"));
    assert(class_addMethod(unsupported, @selector(_scheduleCheckForEveryoneModeExpiry), (IMP)AQUnsupportedTimer, "v@:"));
    objc_registerClassPair(unsupported);
    IMP before = class_getMethodImplementation(unsupported, @selector(_expireEveryoneModeAndOnlySetDefault:));
    assert(!AQInstallEveryoneTimeoutHook(unsupported));
    assert(class_getMethodImplementation(unsupported, @selector(_expireEveryoneModeAndOnlySetDefault:)) == before);
    assert(!unsupportedCalls);

    assert(AQInstallEveryoneTimeoutHook(AQTimeoutMonitor.class));
    IMP installed = class_getMethodImplementation(AQTimeoutMonitor.class, @selector(_expireEveryoneModeAndOnlySetDefault:));
    assert(AQInstallEveryoneTimeoutHook(AQTimeoutMonitor.class));
    assert(class_getMethodImplementation(AQTimeoutMonitor.class, @selector(_expireEveryoneModeAndOnlySetDefault:)) == installed);
    AQTimeoutMonitor *monitor = AQTimeoutMonitor.sharedMonitor;
    [monitor setDiscoverableMode:@"Everyone"]; monitor.deadline = 600; monitor.now = 601;
    [monitor _expireEveryoneModeAndOnlySetDefault:YES];
    assert(monitor.expirations == 0 && [monitor.storedMode isEqual:@"Everyone"]);
    AQSetEveryoneTimeoutDisabled(NO); // First snapshot defaults OFF and restores native expiry.
    assert(monitor.timer); [monitor fireTimer];
    assert(monitor.expirations == 1 && [monitor.mode isEqual:@"Contacts Only"]);

    AQSetEveryoneTimeoutDisabled(YES);
    [monitor setDiscoverableMode:@"Everyone"]; monitor.deadline = 1201; monitor.now = 1202;
    [monitor _scheduleCheckForEveryoneModeExpiry]; [monitor fireTimer];
    assert(!monitor.timer && monitor.expirations == 1 && [monitor.mode isEqual:@"Everyone"]);
    [monitor _expireEveryoneModeAndOnlySetDefault:YES];
    assert(monitor.expirations == 1 && [monitor.storedMode isEqual:@"Everyone"]);
    NSUInteger cancellations = monitor.cancellations;
    AQSetEveryoneTimeoutDisabled(YES); assert(monitor.cancellations == cancellations);
    AQSetEveryoneTimeoutDisabled(NO); assert(monitor.timer);
    assert(monitor.deadline == 1201); // OFF does not grant another ten minutes.
    [monitor fireTimer]; assert(monitor.expirations == 2 && [monitor.mode isEqual:@"Contacts Only"]);

    [monitor setDiscoverableMode:@"Everyone"]; monitor.deadline = 1802; monitor.now = 1203;
    [monitor _scheduleCheckForEveryoneModeExpiry]; assert(monitor.timer);
    AQSetEveryoneTimeoutDisabled(YES); assert(!monitor.timer);
    AQSetEveryoneTimeoutDisabled(NO); assert(monitor.timer && monitor.deadline == 1802);
    [monitor _expireEveryoneModeAndOnlySetDefault:YES];
    assert(monitor.expirations == 3 && [monitor.mode isEqual:@"Everyone"] && [monitor.storedMode isEqual:@"Contacts Only"]);

    for (NSString *mode in @[@"Off", @"Contacts Only"]) {
        AQSetEveryoneTimeoutDisabled(YES);
        [monitor setDiscoverableMode:mode];
        [monitor _expireEveryoneModeAndOnlySetDefault:NO];
        assert([monitor.mode isEqual:mode] && [monitor.storedMode isEqual:mode]);
        AQSetEveryoneTimeoutDisabled(NO);
        assert(!monitor.timer && [monitor.mode isEqual:mode]);
    }
    puts("Everyone timeout preference, startup/timer hooks, manual modes and native restoration PASS");
} return 0; }
