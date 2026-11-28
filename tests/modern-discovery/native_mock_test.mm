#define AQ_MODERN_NATIVE_MOCK 1
#include "AQModernDiscovery.inc"
BOOL AQInstallEndpointMetadata(void) { return YES; }
BOOL AQBrowserOwnsUUID(NSUUID *uuid) { (void)uuid; return NO; }


static NSArray<NSDictionary *> *mockDevices;
static int discoveryStarts, discoveryStops;
@implementation AQNearbyBridge
+ (instancetype)shared { static AQNearbyBridge *bridge; static dispatch_once_t once; dispatch_once(&once, ^{ bridge = [AQNearbyBridge new]; }); return bridge; }
- (NSArray<NSDictionary *> *)discoveredDevices { return mockDevices ?: @[]; }
- (void)startDiscovery { discoveryStarts++; }
- (void)stopDiscovery { discoveryStops++; }
@end

@interface AQFakeTXT : NSObject
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *entries;
@end
@implementation AQFakeTXT
- (instancetype)init { if ((self = [super init])) _entries = [NSMutableDictionary dictionary]; return self; }
@end
@interface AQFakeEndpoint : NSObject
@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) NSString *model;
@property(nonatomic, strong) NSUUID *uuid;
@property(nonatomic, strong) AQFakeTXT *txt;
@end
@implementation AQFakeEndpoint
@end
@interface AQFakeResult : NSObject
@property(nonatomic, strong) AQFakeEndpoint *endpoint;
@property(nonatomic, strong) AQFakeTXT *txt;
@end
@implementation AQFakeResult
@end
static __weak AQFakeEndpoint *lastEndpoint;
static __weak AQFakeResult *lastResult;
static __weak AQFakeTXT *lastTXT;
static int txtKeyCalls;
static BOOL failSecondTXT, failResult;
static nw_endpoint_t FakeApplicationEndpoint(const char *service, const uint8_t *bytes) __attribute__((ns_returns_retained));
static nw_endpoint_t FakeApplicationEndpoint(const char *service, const uint8_t *bytes) {
    if (strcmp(service, "airdrop")) return nil;
    AQFakeEndpoint *endpoint = [AQFakeEndpoint new];
    endpoint.uuid = [[NSUUID alloc] initWithUUIDBytes:bytes];
    lastEndpoint = endpoint;
    return (nw_endpoint_t)(id)endpoint;
}
static nw_browse_result_t FakeCreateResult(nw_endpoint_t endpoint) __attribute__((ns_returns_retained));
static nw_browse_result_t FakeCreateResult(nw_endpoint_t endpoint) {
    if (failResult) return nil;
    AQFakeResult *result = [AQFakeResult new];
    result.endpoint = (AQFakeEndpoint *)(id)endpoint;
    lastResult = result;
    return (nw_browse_result_t)(id)result;
}
static nw_txt_record_t FakeCreateTXT(void) __attribute__((ns_returns_retained));
static nw_txt_record_t FakeCreateTXT(void) {
    AQFakeTXT *txt = [AQFakeTXT new];
    lastTXT = txt;
    return (nw_txt_record_t)(id)txt;
}
static bool FakeSetTXTKey(nw_txt_record_t txt, const char *key, const uint8_t *value, size_t length) {
    txtKeyCalls++;
    if (failSecondTXT && txtKeyCalls == 2) return false;
    NSString *string = [[NSString alloc] initWithBytes:value length:length encoding:NSUTF8StringEncoding];
    if (!string) return false;
    ((AQFakeTXT *)(id)txt).entries[@(key)] = string;
    return true;
}
static void FakeSetName(nw_endpoint_t endpoint, const char *name) { ((AQFakeEndpoint *)(id)endpoint).name = @(name); }
static void FakeSetModel(nw_endpoint_t endpoint, const char *model) { ((AQFakeEndpoint *)(id)endpoint).model = @(model); }
static void FakeSetEndpointTXT(nw_endpoint_t endpoint, nw_txt_record_t txt) { ((AQFakeEndpoint *)(id)endpoint).txt = (AQFakeTXT *)(id)txt; }
static void FakeSetResultTXT(nw_browse_result_t result, nw_txt_record_t txt) { ((AQFakeResult *)(id)result).txt = (AQFakeTXT *)(id)txt; }

static NSUUID *fakeNativeUUID;
static BOOL fakeNativeInspectable = YES;
static BOOL FakeNativeIdentifier(nw_browse_result_t result, NSUUID **uuid) {
    (void)result; if (uuid) *uuid = fakeNativeUUID; return fakeNativeInspectable;
}
static uint32_t fakeType = 2;
static int queues, resultSetters, stateSetters, starts, cancels;
static nw_browser_browse_results_changed_handler_t originalResult;
static nw_browser_state_changed_handler_t originalState;
static nw_browse_descriptor_t FakeCopyDescriptor(nw_browser_t browser) __attribute__((ns_returns_retained));
static nw_browse_descriptor_t FakeCopyDescriptor(nw_browser_t browser) {
    (void)browser;
    return (nw_browse_descriptor_t)(id)[NSObject new];
}
static uint32_t FakeDescriptorType(nw_browse_descriptor_t descriptor) { (void)descriptor; return fakeType; }
static const char *FakeName(nw_browse_descriptor_t descriptor) { (void)descriptor; return "airdrop"; }
static void FakeQueue(nw_browser_t browser, dispatch_queue_t queue) { (void)browser; (void)queue; queues++; }
static void FakeResult(nw_browser_t browser, nw_browser_browse_results_changed_handler_t handler) {
    (void)browser; resultSetters++; originalResult = [handler copy];
}
static void FakeState(nw_browser_t browser, nw_browser_state_changed_handler_t handler) {
    (void)browser; stateSetters++; originalState = [handler copy];
}
static void FakeStart(nw_browser_t browser) { (void)browser; starts++; }
static void FakeCancel(nw_browser_t browser) { (void)browser; cancels++; }
static nw_browse_result_t FakeBuild(NSDictionary *node) { return (nw_browse_result_t)(id)[node copy]; }

static void (*AQSetQueue)(nw_browser_t, dispatch_queue_t);
static void (*AQSetResult)(nw_browser_t, nw_browser_browse_results_changed_handler_t);
static void (*AQSetState)(nw_browser_t, nw_browser_state_changed_handler_t);
static void (*AQStart)(nw_browser_t);
static void (*AQCancel)(nw_browser_t);
static BOOL failHook;
extern "C" void MSHookFunction(void *entry, void *replacement, void **original) {
    *original = failHook ? NULL : entry;
    if (failHook) return;
    if (entry == (void *)FakeQueue) AQSetQueue = (decltype(AQSetQueue))replacement;
    else if (entry == (void *)FakeResult) AQSetResult = (decltype(AQSetResult))replacement;
    else if (entry == (void *)FakeState) AQSetStateHandler = AQSetState = (decltype(AQSetState))replacement;
    else if (entry == (void *)FakeStart) AQStart = (decltype(AQStart))replacement;
    else if (entry == (void *)FakeCancel) AQCancel = (decltype(AQCancel))replacement;
    else NSCAssert(NO, @"unexpected hook entry");
}
extern "C" MSImageRef MSGetImageByName(const char *) { return NULL; }
extern "C" void *MSFindSymbol(MSImageRef, const char *) { return NULL; }


int main(void) {
    @autoreleasepool {
        AQBrowsers = [NSMapTable weakToStrongObjectsMapTable];
        AQCopyDescriptor = FakeCopyDescriptor;
        AQDescriptorType = FakeDescriptorType;
        AQApplicationName = FakeName;
        failHook = YES;
        NSCAssert(!AQInstallResultHook((void *)FakeResult), @"a missing original trampoline fails installation");
        failHook = NO;
        NSCAssert(AQInstallResultHook((void *)FakeResult) && AQInstallQueueHook((void *)FakeQueue) &&
                  AQInstallStateHook((void *)FakeState) && AQInstallStartHook((void *)FakeStart) &&
                  AQInstallCancelHook((void *)FakeCancel), @"Logos installs every hook with its original");
        NSDictionary *unverified = @{@"id": @"U", @"name": @"Unverified", @"uuid": NSUUID.UUID};
        NSCAssert(!AQBuildResult(unverified), @"missing factories fail closed");
        AQCreateApplicationEndpoint = FakeApplicationEndpoint;
        AQCreateBrowseResult = FakeCreateResult;
        AQCreateTXT = FakeCreateTXT;
        AQSetTXTKey = FakeSetTXTKey;
        AQSetName = FakeSetName;
        AQSetModel = FakeSetModel;
        AQSetEndpointTXT = FakeSetEndpointTXT;
        AQSetResultTXT = FakeSetResultTXT;
        AQMetadataReady = YES;
        @autoreleasepool {
            nw_browse_result_t built = AQBuildResult(unverified);
            AQFakeResult *actual = (AQFakeResult *)(id)built;
            NSCAssert(actual && [actual.endpoint.name isEqual:@"Unverified"] && [actual.endpoint.model isEqual:@"Android"] &&
                      [actual.endpoint.uuid isEqual:unverified[@"uuid"]] &&
                      [actual.endpoint.txt.entries[@"deviceRelationship"] isEqual:@"3"] &&
                      [actual.txt.entries[@"deviceRelationship"] isEqual:@"3"] &&
                      [actual.txt.entries[@"aqRevision"] isEqual:@"0"] &&
                      !actual.endpoint.txt.entries[@"aqRevision"] && actual.txt != actual.endpoint.txt,
                      @"builder preserves UUID, name, model and separate TXT records");
        }
        NSCAssert(!lastEndpoint && !lastResult && !lastTXT, @"builder balances +1 ownership");
        AQMetadataReady = NO;
        @autoreleasepool {
            AQFakeResult *fallback = (AQFakeResult *)(id)AQBuildResult(unverified);
            NSCAssert([fallback.endpoint.txt.entries[@"deviceRelationship"] isEqual:@"2"] &&
                      [fallback.txt.entries[@"deviceRelationship"] isEqual:@"2"], @"missing metadata adapter preserves selectable stranger presentation");
        }
        AQMetadataReady = YES;
        txtKeyCalls = 0; failSecondTXT = YES;
        @autoreleasepool { NSCAssert(!AQBuildResult(unverified), @"failed TXT setup must fail closed"); }
        NSCAssert(!lastEndpoint && !lastResult && !lastTXT, @"failed builder releases created objects");
        failSecondTXT = NO;
        txtKeyCalls = 0; failResult = YES;
        @autoreleasepool { NSCAssert(!AQBuildResult(unverified), @"failed result creation must fail closed"); }
        NSCAssert(!lastEndpoint && !lastResult && !lastTXT, @"failed result creation releases endpoint and TXT");
        failResult = NO;
        AQMockBuildResult = FakeBuild;
        NSObject *browserObject = [NSObject new], *otherObject = [NSObject new];
        nw_browser_t browser = (nw_browser_t)(id)browserObject, other = (nw_browser_t)(id)otherObject;
        dispatch_queue_t queue = dispatch_queue_create("airquick.mock.browser", DISPATCH_QUEUE_SERIAL);
        NSMutableArray *events = [NSMutableArray array];
        nw_browser_browse_results_changed_handler_t handler = ^(nw_browse_result_t old, nw_browse_result_t newResult, bool complete) {
            NSCAssert(complete, @"standalone batches must complete");
            [events addObject:@{ @"old": (id)old ?: NSNull.null, @"new": (id)newResult ?: NSNull.null }];
        };
        fakeType = 1;
        AQSetQueue(other, queue);
        AQSetResult(other, handler);
        NSCAssert([AQBrowsers objectForKey:other] == nil && originalResult == handler, @"non-target passes through");
        ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))originalResult)(nil, (nw_browse_result_t)(id)otherObject, true);
        NSCAssert(events.count == 1, @"non-target native callback is forwarded");
        [events removeAllObjects];
        fakeType = 2;
        AQSetQueue(browser, queue);
        AQSetResult(browser, handler);
        NSCAssert(originalResult && originalResult != handler, @"managed native handler is serialized");
        ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))originalResult)(nil, (nw_browse_result_t)(id)browserObject, true);
        dispatch_sync(AQState(browser, NO).publishQueue, ^{});
        NSCAssert(events.count == 1 && events[0][@"new"] == browserObject, @"native add forwarded before ready");
        [events removeAllObjects];
        AQSetResult(browser, nil);
        NSCAssert(!originalResult && !AQState(browser, NO).resultHandler, @"nil handler is forwarded");
        AQSetResult(browser, handler);
        __block int originalStateCalls = 0;
        AQSetState(browser, ^(nw_browser_state_t value, nw_error_t error) { (void)value; (void)error; originalStateCalls++; });
        AQStart(browser);
        AQModernBrowser *state = AQState(browser, NO);
        NSCAssert(state && queues == 2 && resultSetters == 4 && stateSetters == 1 && starts == 1, @"target forwarded");
        NSCAssert(state.stateHandlerInstalled && state.stateHandlerRegistrations == 1, @"existing native state handler is not replaced at start");
        originalState(nw_browser_state_ready, nil);
        NSCAssert(state.ready && originalStateCalls == 1, @"native state is forwarded and tracked");
        uint64_t epoch = state.epoch;
        NSDictionary *one = @{@"id": @"A", @"name": @"Alpha", @"uuid": NSUUID.UUID};
        NSDictionary *two = @{@"id": @"A", @"name": @"Beta", @"uuid": one[@"uuid"]};
        AQPublishOnQueue(state, @[one], epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 1 && events[0][@"old"] == NSNull.null, @"synthetic add reaches original handler");
        ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))originalResult)(nil, (nw_browse_result_t)(id)browserObject, true);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 2 && events[1][@"new"] == browserObject, @"native add forwarded beside synthetic result");
        [events removeLastObject];
        AQPublishOnQueue(state, @[one], epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 1, @"identical snapshot");
        const unichar nulChars[] = {'b', 'a', 'd', 0, 'n', 'a', 'm', 'e'};
        NSString *nulName = [NSString stringWithCharacters:nulChars length:8];
        NSDictionary *invalid = @{@"id": @"X", @"name": nulName, @"uuid": NSUUID.UUID};
        AQPublishOnQueue(state, @[one, invalid], epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 1, @"embedded NUL name rejected");
        AQPublishOnQueue(state, @[two], epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 2 && events[1][@"old"] != NSNull.null && events[1][@"new"] != NSNull.null &&
                  ![events[1][@"old"][@"revision"] isEqual:events[1][@"new"][@"revision"]], @"change carries a new result revision");
        AQPublishOnQueue(state, @[], epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 3 && events[2][@"new"] == NSNull.null, @"remove");
        originalState(nw_browser_state_waiting, nil);
        originalState(nw_browser_state_ready, nil);
        NSCAssert(state.ready && state.needsReset && originalStateCalls == 3, @"ready re-entry requires resync");
        AQPublishOnQueue(state, @[one], epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 3, @"stale generation ignored");
        AQPublishOnQueue(state, @[one], state.epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 4 && !state.needsReset, @"ready re-entry applies fresh snapshot");
        NSDictionary *replacement = @{@"id": @"A", @"name": @"Alpha", @"uuid": NSUUID.UUID};
        AQPublishOnQueue(state, @[replacement], state.epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(events.count == 6 && events[4][@"new"] == NSNull.null && events[5][@"old"] == NSNull.null, @"new UUID removes old before adding replacement");
        AQCancel(browser);
        AQPublishOnQueue(state, @[one], state.epoch, NO);
        dispatch_sync(state.publishQueue, ^{});
        NSCAssert(cancels == 1 && events.count == 6 && [AQBrowsers objectForKey:browser] == nil, @"cancel invalidates");
        NSObject *ephemeralObject = [NSObject new];
        nw_browser_t ephemeralBrowser = (nw_browser_t)(id)ephemeralObject;
        __weak id weakHandler;
        @autoreleasepool {
            NSObject *marker = [NSObject new];
            nw_browser_browse_results_changed_handler_t temporary = [^(nw_browse_result_t old, nw_browse_result_t current, bool done) {
                (void)old; (void)current; (void)done; (void)marker.hash;
            } copy];
            weakHandler = temporary;
            AQSetResult(ephemeralBrowser, temporary);
        }
        NSCAssert(weakHandler && AQState(ephemeralBrowser, NO).resultHandler, @"forwarding wrapper retains the original block");
        @autoreleasepool { AQSetResult(ephemeralBrowser, nil); }
        NSCAssert(!weakHandler, @"nil registration releases original block");
        AQModernBrowser *reentrant = [AQModernBrowser new];
        reentrant.queue = queue;
        reentrant.publishQueue = queue;
        reentrant.running = YES;
        reentrant.ready = YES;
        reentrant.epoch = 9;
        reentrant.published = [NSMutableDictionary dictionary];
        __block int delivered = 0;
        nw_browser_browse_results_changed_handler_t cancelDuringCallback = ^(nw_browse_result_t old, nw_browse_result_t current, bool complete) {
            (void)old; (void)current; (void)complete;
            delivered++;
            @synchronized (reentrant) { reentrant.running = NO; reentrant.epoch++; }
        };
        reentrant.resultHandler = cancelDuringCallback;
        NSDictionary *otherNode = @{@"id": @"B", @"name": @"Second", @"uuid": NSUUID.UUID};
        AQPublishOnQueue(reentrant, @[one, otherNode], 9, NO);
        dispatch_sync(reentrant.publishQueue, ^{});
        NSCAssert(delivered == 1, @"reentrant cancellation stops remaining batch");
        NSCAssert(!AQInstallModernDiscovery(), @"host cannot install iOS hook");

        AQDeviceUUIDs = [NSMutableDictionary dictionary];
        AQPins = [NSMutableDictionary dictionary];
        AQInstalled = YES;
        NSDictionary *deviceA = @{@"id": @"deviceA", @"name": @"Alice"};
        NSDictionary *deviceB = @{@"id": @"deviceB", @"name": @"Alice"};
        mockDevices = @[deviceA, deviceB];
        NSObject *firstObject = [NSObject new], *secondObject = [NSObject new];
        nw_browser_t first = (nw_browser_t)(id)firstObject, second = (nw_browser_t)(id)secondObject;
        AQSetQueue(first, queue); AQSetResult(first, handler); AQStart(first);
        AQSetQueue(second, queue); AQSetResult(second, handler); AQStart(second);
        AQModernBrowser *firstState = AQState(first, NO), *secondState = AQState(second, NO);
        @synchronized (firstState) { firstState.ready = YES; }
        @synchronized (secondState) { secondState.ready = YES; }
        AQModernDiscoverySetSelectionReady(YES);
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSUUID *uuid = AQDeviceUUIDs[@"deviceA"], *uuidB = AQDeviceUUIDs[@"deviceB"];
        NSString *deviceID = @"previous";
        NSCAssert(!AQModernLookupUUID(NSUUID.UUID, &deviceID) && !deviceID, @"unknown UUID clears output");
        __block BOOL offMain = NO;
        dispatch_sync(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
            NSString *value = nil;
            offMain = AQModernLookupUUID(uuid, &value) && [value isEqual:@"deviceA"];
        });
        NSCAssert(offMain, @"lookup supports non-main threads");
        NSCAssert(discoveryStarts == 1 && uuid && uuidB && AQModernLookupUUID(uuid, &deviceID) && [deviceID isEqual:@"deviceA"], @"shared browser starts discovery once");
        NSCAssert(AQModernDiscoveryReserve(@"deviceA", uuid, @"txA") && AQModernDiscoveryReserve(@"deviceB", uuidB, @"txB"), @"reserve available UUIDs");
        NSCAssert(AQModernDiscoveryReserve(@"deviceA", uuid, @"txA") && !AQModernDiscoveryReserve(@"deviceA", uuid, @"other"), @"reservation is idempotent and exclusive");
        AQSnapshot = @[deviceB];
        AQRefresh();
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert(AQModernLookupUUID(uuid, &deviceID) && !deviceID &&
                  [firstState.published[@"deviceA"][@"name"] isEqual:@"Alice"], @"withdrawal before PIN preserves unavailable reserved tile");
        NSCAssert(AQModernDiscoveryReserve(@"deviceA", uuid, @"txA") &&
                  !AQModernDiscoveryReserve(@"deviceA", NSUUID.UUID, @"txA") &&
                  !AQModernDiscoveryReserve(@"deviceA", uuid, @"txOther"), @"disappeared reservation remains exclusive and idempotent");
        NSCAssert(AQModernDiscoverySetPIN(@"deviceA", @"txA", @"1234"), @"matching reservation accepts PIN after withdrawal");
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert([firstState.published[@"deviceA"][@"name"] isEqual:@"1234 · Alice"] &&
                  [firstState.published[@"deviceB"][@"name"] isEqual:@"Alice"] &&
                  [firstState.published[@"deviceA"][@"uuid"] isEqual:uuid], @"PIN applies only to matching ID without changing UUID");
        AQModernDiscoverySetPIN(@"deviceB", @"txB", @"9876");
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert([firstState.published[@"deviceA"][@"name"] isEqual:@"1234 · Alice"] &&
                  [firstState.published[@"deviceB"][@"name"] isEqual:@"9876 · Alice"], @"same-named transfers keep separate PINs");
        AQModernDiscoverySetPIN(@"deviceA", @"txA", @"１２３４");
        AQModernDiscoverySetPIN(@"deviceA", @"txA", @"12a4");
        AQModernDiscoverySetPIN(@"deviceA", @"txA", @"123");
        AQModernDiscoverySetPIN(@"unknown", @"txA", @"4321");
        NSCAssert([AQPins[@"deviceA"][@"pin"] isEqual:@"1234"] && AQPins.count == 2, @"invalid PINs and unknown IDs are ignored");
        AQSnapshot = @[deviceB];
        AQRefresh();
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert(AQModernLookupUUID(uuid, &deviceID) && !deviceID &&
                  [firstState.published[@"deviceA"][@"name"] isEqual:@"1234 · Alice"] &&
                  [firstState.published[@"deviceA"][@"uuid"] isEqual:uuid], @"disappearing transfer keeps PIN visible but unavailable");
        AQSnapshot = mockDevices;
        AQRefresh();
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert(AQModernLookupUUID(uuid, &deviceID) && !deviceID && !AQDeviceUUIDs[@"deviceA"], @"reused ID cannot reactivate in-flight UUID");
        NSCAssert(!AQModernDiscoverySetPIN(@"deviceA", @"old", @"5555") && !AQModernDiscoverySetPIN(@"deviceA", @"old", nil), @"stale token cannot alter reservation");
        NSCAssert([AQPins[@"deviceA"][@"pin"] isEqual:@"1234"], @"stale token cannot update pinned state");
        NSCAssert(AQModernDiscoverySetPIN(@"deviceA", @"txA", nil), @"matching terminal releases reservation");
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSUUID *newUUID = AQDeviceUUIDs[@"deviceA"];
        NSCAssert(newUUID && ![newUUID isEqual:uuid] && AQModernLookupUUID(uuid, &deviceID) && !deviceID &&
                  AQModernLookupUUID(newUUID, &deviceID) && [deviceID isEqual:@"deviceA"] &&
                  [firstState.published[@"deviceA"][@"name"] isEqual:@"Alice"] &&
                  [firstState.published[@"deviceB"][@"name"] isEqual:@"9876 · Alice"], @"terminal clears only matching PIN and rediscovery gets new UUID");
        AQModernDiscoverySetPIN(@"deviceB", @"txB", @"9876");
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert([firstState.published[@"deviceA"][@"name"] isEqual:@"Alice"] &&
                  [firstState.published[@"deviceB"][@"name"] isEqual:@"9876 · Alice"] &&
                  [firstState.published[@"deviceB"][@"uuid"] isEqual:uuidB], @"retarget uses device ID, not same display name");
        AQModernDiscoverySetPIN(@"deviceB", @"txB", nil);
        dispatch_sync(firstState.publishQueue, ^{});
        dispatch_sync(secondState.publishQueue, ^{});
        NSCAssert(!AQPins.count && [firstState.published[@"deviceB"][@"name"] isEqual:@"Alice"], @"cancel clears PIN");
        NSCAssert(AQModernDiscoveryReserve(@"deviceB", uuidB, @"txB2"), @"reserve after previous transfer ends");
        NSCAssert(!AQModernDiscoverySetPIN(@"deviceB", @"txB", nil), @"old terminal cannot release newer reservation");
        AQModernDiscoverySetPIN(@"deviceB", @"txB2", @"1234");
        AQCancel(first); AQRefresh();
        NSCAssert(discoveryStops == 0 && AQPins.count == 1, @"remaining browser retains discovery and PIN");
        AQCancel(second); AQRefresh();
        NSCAssert(discoveryStops == 1 && !AQPins.count && AQModernLookupUUID(newUUID, &deviceID) && !deviceID, @"last stop retires devices and clears PIN");

        NSObject *noStateObject = [NSObject new];
        nw_browser_t noStateBrowser = (nw_browser_t)(id)noStateObject;
        AQSetQueue(noStateBrowser, queue); AQSetResult(noStateBrowser, handler);
        int beforeStateSetters = stateSetters;
        AQStart(noStateBrowser);
        AQModernBrowser *noState = AQState(noStateBrowser, NO);
        NSCAssert(stateSetters == beforeStateSetters + 1 && noState.stateHandlerInstalled &&
                  noState.stateHandlerRegistrations == 1 && originalState, @"start installs missing internal state observer");
        originalState(nw_browser_state_ready, nil);
        AQRefresh(); // Drain the main-queue refresh explicitly in this synchronous mock.
        dispatch_sync(noState.publishQueue, ^{});
        NSCAssert(noState.ready && discoveryStarts == 2 && noState.published.count == 2,
                  @"internal ready observer starts discovery and publishes candidates");
        AQCancel(noStateBrowser); AQRefresh();
        NSCAssert(discoveryStops == 2, @"internal observer browser stops discovery");
        // Queued native deltas cannot reach a replaced handler or a cancelled browser.
        NSObject *raceObject = [NSObject new]; nw_browser_t raceBrowser = (nw_browser_t)(id)raceObject;
        AQSetQueue(raceBrowser, queue);
        __block NSUInteger oldCalls = 0, newCalls = 0;
        AQSetResult(raceBrowser, ^(nw_browse_result_t old, nw_browse_result_t next, bool complete) { (void)old; (void)next; (void)complete; oldCalls++; });
        AQModernBrowser *raceState = AQState(raceBrowser, NO);
        dispatch_semaphore_t entered = dispatch_semaphore_create(0), release = dispatch_semaphore_create(0);
        dispatch_async(raceState.publishQueue, ^{ dispatch_semaphore_signal(entered); dispatch_semaphore_wait(release, DISPATCH_TIME_FOREVER); });
        dispatch_semaphore_wait(entered, DISPATCH_TIME_FOREVER);
        originalResult((nw_browse_result_t)(id)otherObject, (nw_browse_result_t)(id)otherObject, false);
        AQSetResult(raceBrowser, ^(nw_browse_result_t old, nw_browse_result_t next, bool complete) { (void)old; (void)next; (void)complete; newCalls++; });
        dispatch_semaphore_signal(release); dispatch_sync(raceState.publishQueue, ^{});
        NSCAssert(oldCalls == 0 && newCalls == 0, @"replaced callback drops queued old delta");
        entered = dispatch_semaphore_create(0); release = dispatch_semaphore_create(0);
        dispatch_semaphore_t entered2 = entered, release2 = release;
        dispatch_async(raceState.publishQueue, ^{ dispatch_semaphore_signal(entered2); dispatch_semaphore_wait(release2, DISPATCH_TIME_FOREVER); });
        dispatch_semaphore_wait(entered2, DISPATCH_TIME_FOREVER);
        originalResult((nw_browse_result_t)(id)otherObject, (nw_browse_result_t)(id)otherObject, false); AQCancel(raceBrowser);
        dispatch_semaphore_signal(release2); dispatch_sync(raceState.publishQueue, ^{});
        NSCAssert(newCalls == 0, @"cancel drops queued native delta");
        NSUUID *collisionUUID = NSUUID.UUID;
        AQKnownDevices = @{collisionUUID: @"synthetic"}; AQAvailableUUIDs = [NSSet setWithObject:collisionUUID];
        AQMockNativeIdentifier = FakeNativeIdentifier; fakeNativeUUID = collisionUUID;
        AQRecordNativeResult((nw_browse_result_t)(id)otherObject);
        NSString *collisionDevice = @"unexpected";
        NSCAssert(AQModernLookupUUID(collisionUUID, &collisionDevice) && !collisionDevice && [AQNativeUUIDs containsObject:collisionUUID], @"native UUID collision fails closed");
        NSUUID *uncollided = NSUUID.UUID;
        AQKnownDevices = @{uncollided: @"other"}; AQAvailableUUIDs = [NSSet setWithObject:uncollided];
        fakeNativeInspectable = NO; AQRecordNativeResult((nw_browse_result_t)(id)otherObject);
        NSString *disabledDevice = @"unexpected";
        NSCAssert(AQModernLookupUUID(uncollided, &disabledDevice) && !disabledDevice && AQUUIDInspectionFailed, @"uninspectable native result disables QS selection");
        puts("PASS modern native browser hook/diff mock");
    }
    return 0;
}
