#define AQ_ITEM_CACHE_TEST 1
#import "AQModernSelection.inc"

BOOL AQBrowserOwnsUUID(NSUUID *uuid) { (void)uuid; return NO; }
BOOL AQModernLookupUUID(NSUUID *uuid, NSString **device) { (void)uuid; if (device) *device = nil; return NO; }
static BOOL missingOriginal;
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    Method method = class_getInstanceMethod(cls, selector);
    NSCAssert(method && original, @"validated item request selector");
    *original = missingOriginal ? NULL : method_setImplementation(method, replacement);
}

@interface UISUIActivityExtensionItemDataRequest : NSObject <NSSecureCoding>
@property(nonatomic, strong) NSUUID *activityUUID;
@property(nonatomic, copy) NSString *activityType;
@property(nonatomic, copy) NSDictionary *activitySpecificMetadata;
@property(nonatomic) NSInteger maxPreviews;
@end
@implementation UISUIActivityExtensionItemDataRequest
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_activityUUID forKey:@"uuid"];
    [coder encodeObject:_activityType forKey:@"type"];
    [coder encodeObject:_activitySpecificMetadata forKey:@"meta"];
    [coder encodeInteger:_maxPreviews forKey:@"previews"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _activityUUID = [coder decodeObjectOfClass:NSUUID.class forKey:@"uuid"];
        _activityType = [coder decodeObjectOfClass:NSString.class forKey:@"type"];
        _activitySpecificMetadata = [coder decodeObjectOfClasses:[NSSet setWithObjects:NSDictionary.class, NSString.class, nil] forKey:@"meta"];
        _maxPreviews = [coder decodeIntegerForKey:@"previews"];
    }
    return self;
}
@end
@interface UISUIActivityExtensionItemData : NSObject @end
@implementation UISUIActivityExtensionItemData @end
static NSUInteger hostRequests;
static BOOL hostWasMain;
static void (^hostCompletion)(id);
@interface AQItemTestNavigation : NSObject
- (void)airDropViewServiceRequestingSharedItemsWithDataRequest:(id)request completionHandler:(void (^)(id))completion;
@end
@implementation AQItemTestNavigation
- (void)airDropViewServiceRequestingSharedItemsWithDataRequest:(id)request completionHandler:(void (^)(id))completion {
    (void)request; hostWasMain = NSThread.isMainThread; hostRequests++; hostCompletion = [completion copy];
}
@end
static void requestItems(AQItemTestNavigation *navigation, id request, void (^completion)(id)) {
    [navigation airDropViewServiceRequestingSharedItemsWithDataRequest:request completionHandler:completion];
}
static UISUIActivityExtensionItemDataRequest *request(NSString *metadata, NSInteger previews) {
    UISUIActivityExtensionItemDataRequest *r = [UISUIActivityExtensionItemDataRequest new];
    r.activityUUID = NSUUID.UUID; r.activityType = @"com.apple.UIKit.activity.AirDrop";
    r.activitySpecificMetadata = @{@"kind": metadata}; r.maxPreviews = previews; return r;
}
static void drain(void) { [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]]; }
int main() { @autoreleasepool {
    NSCAssert(!AQModernInstallItemRequestObservation(NSObject.class), @"missing selector is not hooked");
    missingOriginal = YES;
    NSCAssert(!AQModernInstallItemRequestObservation(AQItemTestNavigation.class), @"missing original keeps item cache disabled");
    missingOriginal = NO;
    NSCAssert(AQModernInstallItemRequestObservation(AQItemTestNavigation.class), @"item request Logos hook installed");
    NSCAssert(AQModernInstallItemRequestObservation(AQItemTestNavigation.class), @"install is idempotent");
    AQItemTestNavigation *nav = [AQItemTestNavigation new], *other = [AQItemTestNavigation new];
    UISUIActivityExtensionItemDataRequest *a = request(@"one", 3), *b = request(@"one", 3);
    NSCAssert(![a.activityUUID isEqual:b.activityUUID] && [AQItemRequestFingerprint(a) isEqual:AQItemRequestFingerprint(b)], @"only ephemeral activity UUID normalized");
    NSCAssert(![AQItemRequestFingerprint(a) isEqual:AQItemRequestFingerprint(request(@"two", 3))] && ![AQItemRequestFingerprint(a) isEqual:AQItemRequestFingerprint(request(@"one", 4))], @"metadata and request fields differ");
    AQModernItemCacheBegin(nav);
    __block int qs = 0, apple = 0; __block id seen = nil;
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { qs++; seen = item; });
    AQItemRequestFromQS = NO;
    requestItems(nav, b, ^(id item) { apple++; NSCAssert(item == seen, @"same original object"); });
    NSCAssert(hostRequests == 1 && qs == 0 && apple == 0, @"concurrent requests share one host request");
    id data = [UISUIActivityExtensionItemData new];
    hostCompletion(data); hostCompletion(data); drain();
    NSCAssert(qs == 1 && apple == 1 && seen == data, @"duplicate host callback delivers once per waiter");
    requestItems(nav, b, ^(id item) { apple++; NSCAssert(item == data, @"cached object preserved"); });
    drain(); NSCAssert(apple == 2 && hostRequests == 1, @"cached replay is async and avoids host");
    __block int failures = 0;
    requestItems(nav, request(@"other", 3), ^(id item) { if (!item) failures++; });
    requestItems(nav, @"unexpected", ^(id item) { if (!item) failures++; });
    drain(); NSCAssert(failures == 2 && hostRequests == 1, @"different metadata and class fail closed");
    AQModernItemCacheBegin(other); requestItems(other, a, ^(id item) { (void)item; });
    NSCAssert(hostRequests == 2, @"different navigation does not reuse cache");
    AQModernItemCacheEnd(other);
    AQModernItemCacheEnd(nav); AQModernItemCacheBegin(nav);
    __block int oldCalls = 0, newCalls = 0;
    requestItems(nav, a, ^(id item) { (void)item; oldCalls++; });
    void (^stale)(id) = [hostCompletion copy];
    AQModernItemCacheBegin(nav);
    NSCAssert(oldCalls == 0, @"original native completion remains with host after replacement");
    requestItems(nav, a, ^(id item) { (void)item; newCalls++; });
    void (^fresh)(id) = [hostCompletion copy];
    stale(data); drain(); NSCAssert(oldCalls == 1 && newCalls == 0, @"old session callback cannot populate new session");
    fresh(data); drain(); NSCAssert(newCalls == 1 && oldCalls == 1, @"new session gets own data");
    AQModernItemCacheEnd(nav);
    // The stock request may be first; QS must reuse that exact data too.
    AQModernItemCacheBegin(nav);
    NSUInteger before = hostRequests; __block int stockFirst = 0, qsSecond = 0;
    requestItems(nav, a, ^(id item) { if (item == data) stockFirst++; });
    hostCompletion(data); drain();
    AQItemRequestFromQS = YES;
    requestItems(nav, b, ^(id item) { if (item == data) qsSecond++; });
    AQItemRequestFromQS = NO;
    drain(); NSCAssert(hostRequests == before + 1 && stockFirst == 1 && qsSecond == 1, @"stock first and QS second share one host response");
    AQModernItemCacheEnd(nav);
    // A stalled shared host request must not hang both continuations indefinitely.
    AQModernItemCacheBegin(nav); __block int timedOut = 0, retried = 0;
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { if (!item) timedOut++; });
    AQItemRequestFromQS = NO;
    void (^lateHost)(id) = [hostCompletion copy];
    requestItems(nav, b, ^(id item) { if (!item) timedOut++; });
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    NSCAssert(timedOut == 2, @"shared pending host request times out both waiters");
    requestItems(nav, a, ^(id item) { if (item == data) retried++; });
    void (^retryHost)(id) = [hostCompletion copy]; lateHost(data); drain();
    NSCAssert(retried == 0, @"old completion cannot populate new request generation");
    retryHost(data); drain(); NSCAssert(retried == 1, @"retry receives its own response");
    AQModernItemCacheEnd(nav);
    AQModernItemCacheBegin(nav); NSUInteger beforeOffMain = hostRequests; __block int offMainCalls = 0;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        requestItems(nav, a, ^(id item) { if (item == data && NSThread.isMainThread) offMainCalls++; });
    });
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
    while (hostRequests == beforeOffMain && deadline.timeIntervalSinceNow > 0) drain();
    NSCAssert(hostRequests == beforeOffMain + 1 && hostWasMain, @"managed off-main request is serialized onto main");
    hostCompletion(data); drain(); NSCAssert(offMainCalls == 1, @"managed completion is delivered on main");
    AQModernItemCacheEnd(nav);
    // Native-only off-main request queued before session replacement still reaches
    // the original host and cannot populate the replacement session.
    AQModernItemCacheBegin(nav); NSUInteger staleNativeBefore = hostRequests;
    __block int staleNativeCalls = 0; dispatch_semaphore_t queued = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        requestItems(nav, a, ^(id item) { if (item == data) staleNativeCalls++; });
        dispatch_semaphore_signal(queued);
    });
    NSCAssert(dispatch_semaphore_wait(queued, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0, @"off-main request enqueued");
    AQModernItemCacheBegin(nav); drain();
    NSCAssert(hostRequests == staleNativeBefore + 1, @"stale native-only request forwards to original");
    hostCompletion(data); drain(); NSCAssert(staleNativeCalls == 1, @"old native caller receives original completion");
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { (void)item; }); AQItemRequestFromQS = NO;
    NSCAssert(hostRequests == staleNativeBefore + 2, @"old native response not cached in new session");
    AQModernItemCacheEnd(nav);
    // A lone QS request times out before the coordinator deadline and cannot poison retry.
    AQModernItemCacheBegin(nav); __block int singleTimeout = 0, singleRetry = 0;
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { if (!item) singleTimeout++; });
    AQItemRequestFromQS = NO; void (^lateSingle)(id) = [hostCompletion copy];
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    NSCAssert(singleTimeout == 1, @"first QS request has its own timeout");
    requestItems(nav, a, ^(id item) { if (item == data) singleRetry++; });
    void (^singleFresh)(id) = [hostCompletion copy]; lateSingle(data); drain();
    NSCAssert(singleRetry == 0, @"late first QS response cannot poison retry");
    singleFresh(data); drain(); NSCAssert(singleRetry == 1, @"retry gets fresh response");
    AQModernItemCacheEnd(nav);
    // Uninspectable stock-only requests remain on the original native route.
    AQModernItemCacheBegin(nav); NSUInteger priorNative = hostRequests;
    requestItems(nav, @"native-unknown-class", ^(id item) { (void)item; });
    NSCAssert(hostRequests == priorNative + 1, @"uninspectable stock-only request passes through");
    AQModernItemCacheEnd(nav);
    // An unsuccessful native result must not provoke a second host request for QS.
    AQModernItemCacheBegin(nav); NSUInteger failedNativeBefore = hostRequests; __block int failedNativeQS = 0;
    requestItems(nav, a, ^(id item) { (void)item; }); hostCompletion(nil); drain();
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { if (!item) failedNativeQS++; });
    AQItemRequestFromQS = NO; drain();
    NSCAssert(hostRequests == failedNativeBefore + 1 && failedNativeQS == 1, @"failed native data cannot be re-requested for QS");
    requestItems(nav, a, ^(id item) { (void)item; });
    NSCAssert(hostRequests == failedNativeBefore + 2, @"failed QS does not affect subsequent native requests");
    AQModernItemCacheEnd(nav);
    // Before any QS participation, every native request remains native even if metadata changes.
    AQModernItemCacheBegin(nav); NSUInteger nativeBefore = hostRequests; __block int nativeCalls = 0, blockedQS = 0;
    requestItems(nav, a, ^(id item) { if (item == data) nativeCalls++; });
    void (^firstNative)(id) = [hostCompletion copy]; firstNative(data); drain();
    requestItems(nav, request(@"changed", 3), ^(id item) { if (item == data) nativeCalls++; });
    void (^secondNative)(id) = [hostCompletion copy]; secondNative(data); drain();
    NSCAssert(hostRequests == nativeBefore + 2 && nativeCalls == 2, @"different native-only requests both use original");
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { if (!item) blockedQS++; });
    AQItemRequestFromQS = NO; drain();
    NSCAssert(hostRequests == nativeBefore + 2 && blockedQS == 1, @"QS does not guess after multiple native requests");
    AQModernItemCacheEnd(nav);
    AQModernItemCacheBegin(nav); nativeBefore = hostRequests; blockedQS = 0;
    requestItems(nav, @"unknown native", ^(id item) { (void)item; });
    AQItemRequestFromQS = YES;
    requestItems(nav, a, ^(id item) { if (!item) blockedQS++; });
    AQItemRequestFromQS = NO; drain();
    NSCAssert(hostRequests == nativeBefore + 1 && blockedQS == 1, @"QS cannot reuse or repeat uninspectable native request");
    requestItems(nav, @"another native request", ^(id item) { (void)item; });
    NSCAssert(hostRequests == nativeBefore + 2, @"failed QS attempt does not block subsequent native request");
    AQModernItemCacheEnd(nav);
    NSLog(@"AQModernItemCache tests passed");
} }
