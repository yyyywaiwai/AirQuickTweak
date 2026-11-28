#import <Foundation/Foundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <time.h>
#import "AQReceiving.h"
#import "AQEveryoneTimeout.h"

static dispatch_source_t AQModeTimer;
static dispatch_queue_t AQModeQueue;
static BOOL AQModeActive;
static BOOL AQReadInFlight;
static uint64_t AQReadGeneration;
static uint64_t AQModeExpiresAt;
#ifdef AQ_LIFECYCLE_TEST
static const uint64_t AQModeTimeout = NSEC_PER_SEC / 2;
#else
static const uint64_t AQModeTimeout = 4 * NSEC_PER_SEC;
#endif

static BOOL AQIsSharingDaemon(NSString *process) { return [process isEqualToString:@"sharingd"]; }

static BOOL AQShouldReceive(id mode) {
    return [mode isKindOfClass:NSString.class] && [mode isEqualToString:@"Everyone"];
}

static id AQReadMode(CFStringRef domain) {
    if (!CFPreferencesAppSynchronize(domain)) return nil;
    return CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("DiscoverableMode"), domain));
}
static id (*AQModeReader)(CFStringRef) = AQReadMode;

static uint64_t AQMonotonicTime(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_MONOTONIC, &now) != 0) return 0;
    return (uint64_t)now.tv_sec * NSEC_PER_SEC + (uint64_t)now.tv_nsec;
}

static void AQApplyMode(id mode, BOOL bridgeAvailable) {
    BOOL enabled = bridgeAvailable && AQShouldReceive(mode);
    if (enabled == AQModeActive) {
        if (enabled) AQRefreshReceivingIdentity();
        return;
    }
    AQModeActive = enabled;
    NSLog(@"AirQuick: receive mode enabled=%d", enabled);
    if (enabled) AQStartReceiving(); else AQStopReceiving();
}

// Invalidating a read never releases its single-flight slot; only its eventual completion can do that.
static void AQInvalidateMode(void) {
    AQReadGeneration++;
    AQModeExpiresAt = 0;
    AQSetEveryoneTimeoutDisabled(NO);
    AQApplyMode(nil, NO);
}

static void AQExpireModeIfNeeded(void) {
    uint64_t now = AQMonotonicTime();
    if (AQModeActive && (!now || !AQModeExpiresAt || now >= AQModeExpiresAt)) AQInvalidateMode();
}

static void AQPollMode(void) {
    AQExpireModeIfNeeded();
    if (AQReadInFlight) return;
    uint64_t started = AQMonotonicTime();
    if (!started) { AQInvalidateMode(); return; }
    AQReadInFlight = YES;
    uint64_t generation = ++AQReadGeneration;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)AQModeTimeout), dispatch_get_main_queue(), ^{
        if (AQReadInFlight && AQReadGeneration == generation) AQInvalidateMode();
    });
    dispatch_async(AQModeQueue, ^{
        @autoreleasepool {
            id mode = AQModeReader(CFSTR("com.apple.sharingd"));
            BOOL disableTimeout = AQReadEveryoneTimeoutPreference();
            uint64_t observed = AQMonotonicTime();
            dispatch_async(dispatch_get_main_queue(), ^{
                AQReadInFlight = NO;
                if (generation != AQReadGeneration) return;
                uint64_t now = AQMonotonicTime();
                if (!observed || !now || observed < started || now < observed || now - started >= AQModeTimeout || now - observed >= AQModeTimeout) { AQInvalidateMode(); return; }
                AQSetEveryoneTimeoutDisabled(disableTimeout);
                AQApplyMode(mode, NSClassFromString(@"AQNearbyBridge") != Nil);
                if (AQModeActive) {
                    AQModeExpiresAt = observed + AQModeTimeout;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(AQModeExpiresAt - now)), dispatch_get_main_queue(), ^{ AQExpireModeIfNeeded(); });
                } else AQModeExpiresAt = 0;
            });
        }
    });
}

static void AQEveryonePreferencesChanged(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    dispatch_async(dispatch_get_main_queue(), ^{ AQPollMode(); });
}

%ctor {
    if (!AQIsSharingDaemon(NSProcessInfo.processInfo.processName)) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        AQModeQueue = dispatch_queue_create("dev.airquick.receive-preferences", DISPATCH_QUEUE_SERIAL);
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, AQEveryonePreferencesChanged,
            CFSTR("com.yyyywaiwai.airquick/preferences-changed"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        AQModeTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(AQModeTimer, DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC, NSEC_PER_SEC / 4);
        dispatch_source_set_event_handler(AQModeTimer, ^{ AQPollMode(); });
        dispatch_resume(AQModeTimer);
    });
}
