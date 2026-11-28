#import <Foundation/Foundation.h>
#include <assert.h>
#include <unistd.h>
#define AQ_LIFECYCLE_TEST 1
#import "AQLifecycle.inc"

static int starts, stops, calls, refreshes;
static id nextMode;
static BOOL nextDisableTimeout, timeoutDisabled;
static dispatch_semaphore_t entered, releaseRead, returned;
@interface AQNearbyBridge : NSObject @end
@implementation AQNearbyBridge @end
void AQStartReceiving(void) { starts++; }
void AQStopReceiving(void) { stops++; }
void AQRefreshReceivingIdentity(void) { refreshes++; }
BOOL AQReadEveryoneTimeoutPreference(void) { assert(!NSThread.isMainThread); return nextDisableTimeout; }
void AQSetEveryoneTimeoutDisabled(BOOL disabled) { assert(NSThread.isMainThread); timeoutDisabled = disabled; }

static id mockRead(CFStringRef domain) {
    assert(![NSThread isMainThread]);
    calls++;
    dispatch_semaphore_signal(entered);
    dispatch_semaphore_wait(releaseRead, DISPATCH_TIME_FOREVER);
    id mode = nextMode;
    dispatch_semaphore_signal(returned);
    return mode;
}
static void pump(double seconds) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
static void awaitRead(void) {
    assert(dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0);
}
static void finishRead(id mode) {
    nextMode = mode;
    dispatch_semaphore_signal(releaseRead);
    assert(dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0);
    for (int i = 0; i < 100 && AQReadInFlight; i++) pump(0.005);
    assert(!AQReadInFlight);
}

int main() { @autoreleasepool {
    assert(AQIsSharingDaemon(@"sharingd"));
    assert(!AQIsSharingDaemon(@"AirDrop"));
    assert(!AQIsSharingDaemon(nil));
    assert(AQShouldReceive(@"Everyone"));
    assert(!AQShouldReceive(@"Off"));
    assert(!AQShouldReceive(@"Contacts Only"));
    assert(!AQShouldReceive(nil));
    assert(!AQShouldReceive(@1));
    NSString *domain = [@"dev.airquick.test." stringByAppendingString:NSUUID.UUID.UUIDString];
    CFStringRef domainRef = (__bridge CFStringRef)domain;
    CFPreferencesSetAppValue(CFSTR("DiscoverableMode"), CFSTR("Everyone"), domainRef);
    assert(CFPreferencesAppSynchronize(domainRef));
    assert(AQShouldReceive(AQReadMode(domainRef)));
    CFPreferencesSetAppValue(CFSTR("DiscoverableMode"), NULL, domainRef);
    assert(CFPreferencesAppSynchronize(domainRef));
    assert(AQReadMode(domainRef) == nil);
    AQApplyMode(@"Everyone", NO); assert(starts == 0);
    AQApplyMode(@"Everyone", YES); AQApplyMode(@"Everyone", YES); assert(starts == 1 && refreshes == 1);
    AQApplyMode(@"Contacts Only", YES); assert(stops == 1 && refreshes == 1);
    AQApplyMode(@"Everyone", YES); AQApplyMode(@"Off", YES); assert(starts == 2 && stops == 2);
    AQApplyMode(@"Everyone", YES); AQApplyMode(nil, YES); assert(starts == 3 && stops == 3);

    starts = stops = calls = 0;
    entered = dispatch_semaphore_create(0);
    releaseRead = dispatch_semaphore_create(0);
    returned = dispatch_semaphore_create(0);
    AQModeQueue = dispatch_queue_create("dev.airquick.test.preferences", DISPATCH_QUEUE_SERIAL);
    AQModeReader = mockRead;

    timeoutDisabled = YES; // Model the startup hold before any preference snapshot has completed.
    AQPollMode(); awaitRead();
    pump(0.65);
    assert(!timeoutDisabled && !AQModeActive && AQReadInFlight && starts == 0 && stops == 0);
    finishRead(@"Everyone"); assert(!timeoutDisabled && !AQModeActive && starts == 0);
    calls = 0;

    nextDisableTimeout = YES;
    AQPollMode(); awaitRead();
    for (int i = 0; i < 5; i++) AQPollMode();
    assert(calls == 1 && AQReadInFlight && starts == 0);
    finishRead(@"Everyone"); assert(starts == 1 && AQModeActive);
    assert(timeoutDisabled);

    AQPollMode(); awaitRead();
    for (int i = 0; i < 5; i++) AQPollMode();
    assert(calls == 2 && AQReadInFlight);
    pump(0.65);
    assert(stops == 1 && !AQModeActive && AQReadInFlight);
    assert(!timeoutDisabled);
    for (int i = 0; i < 5; i++) AQPollMode();
    assert(calls == 2 && AQReadInFlight);
    finishRead(@"Everyone"); assert(starts == 1 && !AQModeActive);
    assert(!timeoutDisabled); // A late snapshot must not restore an expired preference.

    AQPollMode(); awaitRead(); finishRead(@"Everyone");
    assert(starts == 2 && AQModeActive);
    assert(timeoutDisabled);
    nextDisableTimeout = NO;
    AQPollMode(); awaitRead(); finishRead(nil);
    assert(stops == 2 && !AQModeActive);
    assert(!timeoutDisabled);

    AQPollMode(); awaitRead(); finishRead(@"Everyone");
    assert(starts == 3 && AQModeActive);
    AQPollMode(); awaitRead();
    AQInvalidateMode(); assert(stops == 3 && !AQModeActive);
    finishRead(@"Everyone"); assert(starts == 3 && !AQModeActive);
    AQPollMode(); awaitRead(); finishRead(@"Contacts Only"); assert(starts == 3 && !AQModeActive);
    AQPollMode(); awaitRead(); finishRead(@"Off"); assert(starts == 3 && !AQModeActive);

    AQPollMode(); awaitRead();
    nextMode = @"Everyone"; dispatch_semaphore_signal(releaseRead);
    assert(dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0);
    usleep(650000); // Simulate the main queue being unable to process the completed read in time.
    for (int i = 0; i < 100 && AQReadInFlight; i++) pump(0.005);
    assert(!AQReadInFlight && starts == 3 && !AQModeActive);

    AQPollMode(); awaitRead();
    nextMode = @"Everyone"; dispatch_semaphore_signal(releaseRead);
    assert(dispatch_semaphore_wait(returned, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0);
    usleep(300000);
    for (int i = 0; i < 100 && AQReadInFlight; i++) pump(0.005);
    assert(!AQReadInFlight && starts == 4 && AQModeActive);
    pump(0.3);
    assert(stops == 4 && !AQModeActive);

    nextDisableTimeout = YES;
    AQEveryonePreferencesChanged(NULL, NULL, NULL, NULL, NULL);
    pump(0.005); awaitRead(); finishRead(@"Everyone");
    assert(timeoutDisabled && AQModeActive && starts == 5);
    nextDisableTimeout = NO;
    AQEveryonePreferencesChanged(NULL, NULL, NULL, NULL, NULL);
    pump(0.005); awaitRead(); finishRead(@"Everyone");
    assert(!timeoutDisabled && AQModeActive && starts == 5 && stops == 4);
    puts("AQLifecycle asynchronous expiry tests passed");
} }
