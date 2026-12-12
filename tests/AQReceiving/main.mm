#import <Foundation/Foundation.h>
#import <objc/runtime.h>

extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    *original = method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
}
#import "../../Sources/AirQuickTweak/AQReceiving.h"
#include <assert.h>

void AQReceivingTestSetServer(id instance);
void AQReceivingTestRespond(NSString *nativeID, BOOL accepted, NSURL *destination);
BOOL AQReceivingTestServerCancel(NSString *nativeID);
void AQReceivingTestServerAccept(NSString *nativeID, NSURL *destination);
void AQReceivingTestReceiveAccept(NSString *nativeID, NSURL *destination);
BOOL AQReceivingTestReceiveCancel(NSString *nativeID);
NSUInteger AQReceivingTestOriginalAcceptCalls(void);
NSUInteger AQReceivingTestOriginalCancelCalls(void);
void (^AQReceivingTestCaptureResponse(NSString *nativeID, BOOL accepted))(void);
static NSMutableArray *states;
static NSMutableDictionary<NSString *, NSString *> *claims;
static NSMutableArray *infos;
static BOOL consent;
static BOOL rejected;
static int cancellations;
static NSUInteger responses;
static int identityRefreshes;
static NSString *visibleSender;
static NSString *observedBundle;
static NSString *observedDescription;
static NSSet *observedFiles;
static BOOL holdAsk;
static BOOL failAsk;
static BOOL noDestination;
static BOOL holdTerminal;
static NSUInteger invalidations;
static NSString *latestNativeID;
static NSString *forcedNativeID;
static NSString *lastResponseID;
static void (^pendingAsk)(BOOL, NSURL *, NSError *);
static void (^pendingTerminal)(BOOL, NSURL *, NSError *);
#ifndef AQ_INTEGRATED_REAL_BRIDGE
@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
@end
@implementation AQNearbyBridge
+ (instancetype)shared { static AQNearbyBridge *b; static dispatch_once_t once; dispatch_once(&once, ^{ b = [self new]; }); return b; }
- (void)startReceiving {}
- (void)stopReceiving {}
- (void)refreshLocalIdentity { identityRefreshes++; }
- (void)cancelTransfer:(NSString *)identifier { cancellations++; }
- (BOOL)aqClaimNativeCancel:(NSString *)identifier {
    @synchronized (claims) {
        NSString *state = claims[identifier];
        if ([state isEqual:@"publishing"]) return NO;
        if (state) claims[identifier] = @"cancelled";
        return YES;
    }
}
- (void)aqReleaseNativeTransfer:(NSString *)identifier { @synchronized (claims) { [claims removeObjectForKey:identifier]; } }
- (void)respondToTransfer:(NSString *)identifier accept:(BOOL)accept destination:(NSURL *)destination { responses++; lastResponseID = identifier; consent = accept && destination.isFileURL; rejected = !accept; }
@end
#endif
@interface TestManager : NSObject @end
@implementation TestManager
- (dispatch_queue_t)dispatchQueue { return dispatch_get_main_queue(); }
- (void)updateTransferWithIdentifier:(NSString *)identifier withState:(NSInteger)state information:(NSDictionary *)information completionHandler:(void (^)(BOOL, NSURL *, NSError *))completion {
    [states addObject:@(state)]; [infos addObject:information];
    if (state == 1 && holdAsk) pendingAsk = [completion copy];
    else if (state == 1 && failAsk) completion(NO, nil, [NSError errorWithDomain:@"test" code:9 userInfo:nil]);
    else if (state == 1 && noDestination) completion(YES, nil, nil);
    else if ((state == 4 || state == 5) && holdTerminal) pendingTerminal = [completion copy];
    else completion(YES, [NSURL fileURLWithPath:@"/tmp/airquick-tests" isDirectory:YES], nil);
}
@end
@interface CRKConcreteSharingAirDropTransfer : NSObject
@property(nonatomic, copy) NSString *mockIdentifier;
@end
@implementation CRKConcreteSharingAirDropTransfer
- (instancetype)initWithAutoAccept:(BOOL)accept hideProgress:(BOOL)hidden senderName:(NSString *)name previewImageData:(NSData *)preview bundleID:(NSString *)bundle sourceBundleID:(NSString *)source itemsDescription:(NSString *)description fileURLs:(NSSet *)urls resultHandler:(void (^)(NSString *, BOOL, NSError *))handler {
    assert(!accept && !hidden && urls && handler);
    if ((self = [super init])) { visibleSender = name; observedBundle = bundle; observedFiles = urls; observedDescription = description; self.mockIdentifier = forcedNativeID ?: NSUUID.UUID.UUIDString; latestNativeID = self.mockIdentifier; }
    return self;
}
- (NSString *)identifier { return self.mockIdentifier; }
- (id)manager { static TestManager *manager; static dispatch_once_t once; dispatch_once(&once, ^{ manager = [TestManager new]; }); return manager; }
- (NSDictionary *)transferInfoDictionary {
    NSURL *file = observedFiles.anyObject;
    NSMutableDictionary *info = [@{@"AutoAccept": @NO, @"BundleID": observedBundle} mutableCopy];
    if (file) info[@"Files"] = @[@{@"FileName": file.lastPathComponent, @"FileType": @"public.plain-text"}];
    return info;
}
- (void)invalidate { invalidations++; }
@end
static void flush(void) { for (int i = 0; i < 5; i++) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]]; }
static void emit(NSDictionary *event) { [NSNotificationCenter.defaultCenter postNotificationName:@"AQTransferChanged" object:nil userInfo:event]; flush(); }
int main() { @autoreleasepool {
    states = [NSMutableArray array]; infos = [NSMutableArray array]; claims = [NSMutableDictionary dictionary];
    TestManager *server = [TestManager new];
    AQReceivingTestSetServer(server);
    AQRefreshReceivingIdentity(); flush(); assert(identityRefreshes == 0);
    AQStartReceiving(); flush();
    AQRefreshReceivingIdentity(); flush(); assert(identityRefreshes == 1);
    // Real Apple IDs are not in the AQ map: original callbacks must run and
    // must not create a QS response or touch our incoming transfers.
    AQReceivingTestServerAccept(@"apple-native-id", [NSURL fileURLWithPath:@"/tmp" isDirectory:YES]);
    assert(AQReceivingTestServerCancel(@"apple-native-id")); flush();
    assert(AQReceivingTestOriginalAcceptCalls() == 1 && AQReceivingTestOriginalCancelCalls() == 1 && !consent && cancellations == 0);
    AQReceivingTestSetServer(nil);
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"no-server", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"hello.txt", @"size":@100}]});
    assert(cancellations == 1 && states.count == 0 && !consent);
    AQReceivingTestSetServer(server);
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-1", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"hello.txt", @"size":@100}]});
    assert(states.count == 1 && [states[0] integerValue] == 1 && !consent && [visibleSender containsString:@"1234"]);
    assert([infos[0][@"BundleID"] isEqual:@"com.apple.DocumentsApp"] && [infos[0][@"Files"][0][@"FileName"] isEqual:@"hello.txt"] && [infos[0][@"Files"][0][@"FileType"] isEqual:@"public.plain-text"]);
    AQReceivingTestRespond(@"not-native-id", YES, nil); flush(); assert(!consent);
    AQReceivingTestServerAccept(latestNativeID, nil); flush(); assert(consent && AQReceivingTestOriginalAcceptCalls() == 2);
    emit(@{@"direction":@"incoming", @"state":@"receiving", @"id":@"transfer-1", @"progress":@0.5});
    assert([states[1] integerValue] == 2 && [infos[1][@"BytesCopied"] intValue] == 50);
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"transfer-1", @"urls":@[[NSURL fileURLWithPath:@"/tmp/airquick-tests/hello.txt"]]});
    assert([states[2] integerValue] == 5 && [infos[2][@"Items"] count] == 1);
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"folder", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[
        @{@"name":@"same.txt", @"size":@2, @"parentFolder":@"Album/A"}, @{@"name":@"same.txt", @"size":@3, @"parentFolder":@"Album/B"}]});
    assert(observedFiles.count == 1 && [[observedFiles.anyObject lastPathComponent] isEqual:@"Album"]);
    assert([infos.lastObject[@"Files"][0][@"FileType"] isEqual:@"public.folder"]);
    AQReceivingTestRespond(latestNativeID, YES, nil); flush();
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"folder", @"urls":@[
        [NSURL fileURLWithPath:@"/tmp/airquick-tests/Album/A/same.txt"], [NSURL fileURLWithPath:@"/tmp/airquick-tests/Album/B/same.txt"]]});
    assert([states.lastObject integerValue] == 5 && [infos.lastObject[@"Items"] count] == 1);
    assert([[infos.lastObject[@"Items"][0] lastPathComponent] isEqual:@"Album"]);
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-2", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"../bad", @"size":@1}]});
    assert(rejected);
    rejected = NO; consent = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-3", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"ok.txt", @"size":@1}]});
    AQReceivingTestRespond(latestNativeID, NO, nil); flush(); assert(rejected && !consent);
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"transfer-3"});
    assert([states.lastObject integerValue] == 3);
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-4", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"ok.txt", @"size":@1}]});
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"transfer-4"});
    assert([states.lastObject integerValue] == 4 && infos.lastObject[@"Error"]);
    NSUInteger priorStates = states.count, priorInvalidations = invalidations;
    holdTerminal = YES; consent = NO; rejected = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"failed-before-retry", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"old.txt", @"size":@1}]});
    NSString *oldNativeID = [latestNativeID copy];
    AQReceivingTestRespond(oldNativeID, YES, nil); flush(); assert(consent);
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"failed-before-retry"});
    assert(pendingTerminal && invalidations == priorInvalidations && [states[priorStates + 1] integerValue] == 4);
    holdTerminal = NO; consent = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"fresh-after-failure", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"new.txt", @"size":@1}]});
    NSString *freshNativeID = [latestNativeID copy];
    assert(![freshNativeID isEqual:oldNativeID] && [states[priorStates + 2] integerValue] == 1 && !consent);
    pendingTerminal(YES, [NSURL fileURLWithPath:@"/tmp/airquick-tests" isDirectory:YES], nil); pendingTerminal = nil; flush();
    assert(invalidations == priorInvalidations + 1);
    AQReceivingTestRespond(oldNativeID, YES, nil); flush(); assert(!consent);
    AQReceivingTestRespond(freshNativeID, YES, nil); flush(); assert(consent);
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"fresh-after-failure"});
    assert([states.lastObject integerValue] == 4 && invalidations == priorInvalidations + 2);
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-6", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"ok.txt", @"size":@1}]});
    AQReceivingTestRespond(latestNativeID, YES, nil); flush();
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"transfer-6", @"urls":@[[NSURL URLWithString:@"https://example.invalid/file"]]});
    assert([states.lastObject integerValue] == 4);
    failAsk = YES; rejected = NO; consent = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-fail", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"fail.txt", @"size":@1}]});
    assert(rejected && !consent); failAsk = NO;
    noDestination = YES; rejected = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-no-dest", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"fail.txt", @"size":@1}]});
    assert(rejected && !consent); noDestination = NO;
    holdAsk = YES; consent = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"transfer-5", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"wait.txt", @"size":@1}]});
    AQReceivingTestRespond(latestNativeID, YES, [NSURL fileURLWithPath:@"/tmp/airquick-tests" isDirectory:YES]); flush(); assert(!consent);
    NSUInteger waitingCount = states.count;
    emit(@{@"direction":@"incoming", @"state":@"receiving", @"id":@"transfer-5", @"progress":@0.5});
    assert(states.count == waitingCount);
    pendingAsk(YES, [NSURL fileURLWithPath:@"/tmp/airquick-tests" isDirectory:YES], nil); flush(); assert(consent);
    AQStopReceiving(); flush();
    AQStartReceiving(); flush(); holdAsk = NO; consent = NO; rejected = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"text-fixture", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"text", @"files":@[@{@"name":@"text.txt", @"size":@1}]});
    assert([states.lastObject integerValue] == 1 && !consent && observedFiles.count == 1);
    AQReceivingTestRespond(latestNativeID, NO, nil); flush();
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"text-fixture"});
    assert([states.lastObject integerValue] == 3);
    NSDictionary *urlAsk = @{@"direction":@"incoming", @"state":@"consent", @"id":@"url-1", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"url", @"files":@[], @"textDescription":@"untrusted title"};
    emit(urlAsk);
    assert([states.lastObject integerValue] == 1 && !consent && observedFiles.count == 0 && !infos.lastObject[@"Files"]);
    assert([observedDescription isEqual:@"リンク"] && [observedBundle isEqual:@"com.apple.DocumentsApp"]);
    AQReceivingTestRespond(latestNativeID, YES, nil); flush(); assert(consent);
    NSURL *link = [NSURL URLWithString:@"https://example.invalid/path"];
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"url-1", @"urls":@[link]});
    assert([states.lastObject integerValue] == 5 && [infos.lastObject[@"Items"] isEqual:@[link]]);

    NSMutableDictionary *event = [urlAsk mutableCopy]; event[@"id"] = @"url-decline";
    consent = NO; rejected = NO; emit(event);
    AQReceivingTestRespond(latestNativeID, NO, nil); flush(); assert(rejected && !consent);
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"url-decline"});
    assert([states.lastObject integerValue] == 3);

    event[@"id"] = @"url-cancel"; consent = NO; emit(event);
    emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"url-cancel"});
    assert([states.lastObject integerValue] == 3 && !consent);

    event[@"id"] = @"url-no-consent"; rejected = NO; emit(event);
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"url-no-consent", @"urls":@[link]});
    assert(rejected && !consent && [states.lastObject integerValue] == 4);

    NSString *longPath = [@"a" stringByPaddingToLength:4 * 1024 * 1024 withString:@"a" startingAtIndex:0];
    NSURL *oversized = [NSURL URLWithString:[@"https://example.invalid/" stringByAppendingString:longPath]];
    assert(oversized);
    NSArray *badURLs = @[@[], @[[NSURL fileURLWithPath:@"/tmp/a"]], @[[NSURL URLWithString:@"https:///missing-host"]], @[[NSURL URLWithString:@"ftp://example.invalid/a"]], @[link, link], @[oversized]];
    for (NSUInteger i = 0; i < badURLs.count; i++) {
        NSString *identifier = [NSString stringWithFormat:@"bad-url-%lu", (unsigned long)i];
        event[@"id"] = identifier; consent = NO; emit(event);
        AQReceivingTestRespond(latestNativeID, YES, nil); flush(); assert(consent);
        emit(@{@"direction":@"incoming", @"state":@"finished", @"id":identifier, @"urls":badURLs[i]});
        assert([states.lastObject integerValue] == 4 && infos.lastObject[@"Error"]);
    }
    event[@"id"] = @"unknown-kind"; event[@"kind"] = @"unknown"; rejected = NO; emit(event); assert(rejected);
    event[@"kind"] = @"url"; event[@"id"] = @"bad-title"; event[@"textDescription"] = [@"a" stringByPaddingToLength:1025 withString:@"a" startingAtIndex:0]; rejected = NO; emit(event); assert(rejected);
    event[@"id"] = @"mixed-url"; event[@"textDescription"] = @"link"; event[@"files"] = @[@{@"name":@"file.txt", @"size":@1}]; rejected = NO; emit(event); assert(rejected);
    // A duplicate AQ native ID must never overwrite another transfer's route.
    forcedNativeID = @"fixture-collision-id";
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"collision-first", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"first.txt", @"size":@1}]});
    NSUInteger beforeCollisionStates = states.count, beforeCollisionInvalidations = invalidations;
    rejected = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"collision-second", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"second.txt", @"size":@1}]});
    assert(rejected && [lastResponseID isEqual:@"collision-second"] && states.count == beforeCollisionStates && invalidations == beforeCollisionInvalidations + 1);
    consent = NO; AQReceivingTestServerAccept(forcedNativeID, nil); flush();
    assert(consent && [lastResponseID isEqual:@"collision-first"]);
    emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"collision-first"});
    // Old queued native callbacks cannot be reattributed if the same native ID
    // is later reused by a new AQ transfer.
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"reuse-old", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"old.txt", @"size":@1}]});
    void (^oldAccept)(void) = AQReceivingTestCaptureResponse(forcedNativeID, YES);
    void (^oldCancel)(void) = AQReceivingTestCaptureResponse(forcedNativeID, NO);
    emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"reuse-old"});
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"reuse-new", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"new.txt", @"size":@1}]});
    consent = NO; rejected = NO; NSUInteger oldCancels = cancellations;
    oldAccept(); oldCancel(); flush();
    assert(!consent && !rejected && cancellations == oldCancels);
    AQReceivingTestServerAccept(forcedNativeID, nil); flush();
    assert(consent && [lastResponseID isEqual:@"reuse-new"]);
    emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"reuse-new"});
    forcedNativeID = nil;
    // A native cancel first wins before publication, and preserves original side effects.
    NSUInteger originalCalls = 0;
    if (AQReceivingTestServerCancel(@"not-our-native-id")) originalCalls++;
    // An owned LAN transfer has no P2P claim and must still call original.
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"lan-cancel", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"lan.txt", @"size":@1}]});
    if (AQReceivingTestServerCancel(latestNativeID)) originalCalls++;
    flush(); emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"lan-cancel"});
    claims[@"cancel-wins"] = @"active";
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"cancel-wins", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"cancel.txt", @"size":@1}]});
    AQReceivingTestRespond(latestNativeID, YES, nil); flush();
    if (AQReceivingTestServerCancel(latestNativeID)) originalCalls++;
    flush(); assert([claims[@"cancel-wins"] isEqual:@"cancelled"] && originalCalls == 3);
    emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"cancel-wins"});
    assert(claims[@"cancel-wins"] == nil);

    // Publication first suppresses only our native cancel, through terminal completion.
    claims[@"publish-wins"] = @"publishing";
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"publish-wins", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"publish.txt", @"size":@1}]});
    NSString *publishingNative = [latestNativeID copy]; AQReceivingTestRespond(publishingNative, YES, nil); flush();
    if (AQReceivingTestServerCancel(publishingNative)) originalCalls++;
    assert(originalCalls == 3);
    holdTerminal = YES;
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"publish-wins", @"urls":@[[NSURL fileURLWithPath:@"/tmp/publish.txt"]]});
    assert(pendingTerminal && [states.lastObject integerValue] == 5);
    assert(!AQReceivingTestServerCancel(publishingNative));
    pendingTerminal(YES, [NSURL fileURLWithPath:@"/tmp/airquick-tests" isDirectory:YES], nil); pendingTerminal = nil; holdTerminal = NO; flush();
    assert(claims[@"publish-wins"] == nil && AQReceivingTestServerCancel(publishingNative));

    // Stop removes normal transfers but keeps a publishing native UI and its
    // observer until its terminal update completes; restart never duplicates it.
    claims[@"stop-publishing"] = @"publishing";
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"stop-publishing", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"keep.txt", @"size":@1}]});
    NSString *keepNative = [latestNativeID copy]; AQReceivingTestRespond(keepNative, YES, nil); flush();
    claims[@"stop-cancel"] = @"active";
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"stop-cancel", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"drop.txt", @"size":@1}]});
    NSUInteger beforeStop = invalidations;
    AQStopReceiving(); flush();
    assert(invalidations == beforeStop + 1 && claims[@"stop-cancel"] == nil && [claims[@"stop-publishing"] isEqual:@"publishing"]);
    assert(!AQReceivingTestServerCancel(keepNative));
    // A queued consent arriving after Off must not create another native prompt.
    NSUInteger offStateCount = states.count; rejected = NO;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"late-after-stop", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"late.txt", @"size":@1}]});
    assert(states.count == offStateCount && rejected);
    NSUInteger beforeTerminal = states.count;
    NSDictionary *terminal = @{@"direction":@"incoming", @"state":@"finished", @"id":@"stop-publishing", @"urls":@[[NSURL fileURLWithPath:@"/tmp/keep.txt"]]};
    emit(terminal); // The retained observer must still process terminal while off.
    assert(states.count == beforeTerminal + 1 && [states.lastObject integerValue] == 5 && claims[@"stop-publishing"] == nil);
    emit(terminal); assert(states.count == beforeTerminal + 1);
    AQStartReceiving(); flush(); // Re-add exactly one observer after deferred cleanup.
    beforeTerminal = states.count;
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"after-deferred-stop", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"fresh.txt", @"size":@1}]});
    assert(states.count == beforeTerminal + 1);
    // A restart while publication is still pending reuses the retained observer.
    AQStopReceiving(); flush(); AQStartReceiving(); flush();
    claims[@"restart-publishing"] = @"publishing";
    emit(@{@"direction":@"incoming", @"state":@"consent", @"id":@"restart-publishing", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"again.txt", @"size":@1}]});
    AQReceivingTestRespond(latestNativeID, YES, nil); flush();
    AQStopReceiving(); flush(); AQStartReceiving(); flush();
    beforeTerminal = states.count;
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"restart-publishing", @"urls":@[[NSURL fileURLWithPath:@"/tmp/again.txt"]]});
    assert(states.count == beforeTerminal + 1 && [states.lastObject integerValue] == 5 && claims[@"restart-publishing"] == nil);
    // The normal delegate must work without any Classroom delegate callback.
    NSUInteger priorResponses = responses, priorAcceptCalls = AQReceivingTestOriginalAcceptCalls(), priorCancelCalls = AQReceivingTestOriginalCancelCalls();
    int priorCancels = cancellations;
    AQReceivingTestReceiveAccept(@"apple-receiver-id", nil);
    assert(AQReceivingTestReceiveCancel(@"apple-receiver-id")); flush();
    assert(responses == priorResponses && cancellations == priorCancels);
    assert(AQReceivingTestOriginalAcceptCalls() == priorAcceptCalls + 1 && AQReceivingTestOriginalCancelCalls() == priorCancelCalls + 1);
    NSMutableDictionary *fallback = [@{@"direction":@"incoming", @"state":@"consent", @"id":@"fallback-accept", @"deviceName":@"Android", @"pin":@"1234", @"kind":@"files", @"files":@[@{@"name":@"fallback.txt", @"size":@1}]} mutableCopy];
    consent = NO; emit(fallback);
    NSString *fallbackNative = latestNativeID;
    AQReceivingTestReceiveAccept(fallbackNative, nil); flush();
    assert(consent && responses == priorResponses + 1);
    AQReceivingTestServerAccept(fallbackNative, nil); flush();
    assert(responses == priorResponses + 1);
    assert(AQReceivingTestReceiveCancel(fallbackNative) && AQReceivingTestServerCancel(fallbackNative)); flush();
    assert(cancellations == priorCancels + 1);
    emit(@{@"direction":@"incoming", @"state":@"cancelled", @"id":@"fallback-accept"});
    fallback[@"id"] = @"fallback-decline"; emit(fallback); priorResponses = responses; priorCancels = cancellations;
    assert(AQReceivingTestReceiveCancel(latestNativeID) && AQReceivingTestServerCancel(latestNativeID)); flush();
    assert(responses == priorResponses + 1 && rejected && cancellations == priorCancels);
    emit(@{@"direction":@"incoming", @"state":@"failed", @"id":@"fallback-decline"});
    holdAsk = YES; consent = NO; fallback[@"id"] = @"fallback-wait"; emit(fallback); priorResponses = responses;
    AQReceivingTestReceiveAccept(latestNativeID, nil); flush(); assert(!consent && responses == priorResponses);
    pendingAsk(YES, [NSURL fileURLWithPath:@"/tmp/airquick-tests" isDirectory:YES], nil); pendingAsk = nil; holdAsk = NO; flush();
    assert(consent && responses == priorResponses + 1);
    claims[@"fallback-wait"] = @"publishing";
    assert(!AQReceivingTestReceiveCancel(latestNativeID) && !AQReceivingTestServerCancel(latestNativeID));
    emit(@{@"direction":@"incoming", @"state":@"finished", @"id":@"fallback-wait", @"urls":@[[NSURL fileURLWithPath:@"/tmp/fallback.txt"]]});
    AQStopReceiving(); flush(); puts("AQReceiving tests passed");
} return 0; }
