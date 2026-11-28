#import "AQEveryoneTimeout.h"
#import "AQHookSignature.h"
#import <CoreFoundation/CoreFoundation.h>
#import <atomic>

@interface AQEveryoneStatusMonitor : NSObject
+ (instancetype)sharedMonitor;
- (void)_expireEveryoneModeAndOnlySetDefault:(BOOL)onlySetDefault;
- (void)_cancelCheckForEveryoneModeExpiry;
- (void)_scheduleCheckForEveryoneModeExpiry;
@end

static Class AQEveryoneMonitorClass;
// Hold startup expiry until the asynchronous snapshot arrives, bounded by the lifecycle's four-second timeout.
static std::atomic<bool> AQSuppressEveryoneTimeout{true};

BOOL AQReadEveryoneTimeoutPreference(void) {
    CFStringRef domain = CFSTR("com.yyyywaiwai.airquick");
    if (!CFPreferencesAppSynchronize(domain)) return NO;
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("DisableEveryoneTimeout"), domain));
    return value && CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() && [value boolValue];
}

void AQSetEveryoneTimeoutDisabled(BOOL disabled) {
    NSCAssert(NSThread.isMainThread, @"Everyone timeout settings must be applied on the main queue");
    bool previous = AQSuppressEveryoneTimeout.exchange(disabled);
    if (previous == (bool)disabled || !AQEveryoneMonitorClass) return;
    AQEveryoneStatusMonitor *monitor = [AQEveryoneMonitorClass sharedMonitor];
    if (disabled) [monitor _cancelCheckForEveryoneModeExpiry];
    else [monitor _scheduleCheckForEveryoneModeExpiry];
}

%group AQEveryoneTimeout
%hook AQEveryoneStatusMonitor
- (void)_expireEveryoneModeAndOnlySetDefault:(BOOL)onlySetDefault {
    if (AQSuppressEveryoneTimeout.load()) {
        [self _cancelCheckForEveryoneModeExpiry];
        return;
    }
    %orig;
}
%end
%end

static BOOL AQInstallEveryoneTimeoutHook(Class cls) {
    if (AQEveryoneMonitorClass) return YES;
    const char *arguments[] = {@encode(BOOL)};
    SEL expire = NSSelectorFromString(@"_expireEveryoneModeAndOnlySetDefault:");
    if (!AQMethodMatchesSignature(object_getClass(cls), @selector(sharedMonitor), "@", NULL, 0) ||
        !AQMethodMatches(cls, expire, arguments, 1) ||
        !AQMethodMatches(cls, @selector(_cancelCheckForEveryoneModeExpiry), NULL, 0) ||
        !AQMethodMatches(cls, @selector(_scheduleCheckForEveryoneModeExpiry), NULL, 0)) return NO;
    %init(AQEveryoneTimeout, AQEveryoneStatusMonitor = cls);
    AQEveryoneMonitorClass = cls;
    return YES;
}

#ifndef AQ_EVERYONE_TIMEOUT_TEST
%ctor {
    if (![NSProcessInfo.processInfo.processName isEqualToString:@"sharingd"]) return;
    if (!AQInstallEveryoneTimeoutHook(NSClassFromString(@"SDStatusMonitor")))
        NSLog(@"AirQuick: Everyone timeout hook unavailable; native expiry preserved");
}
#endif
