#import "AQModernDiscovery.h"
#import "AQEndpointMetadata.h"

static NSObject *AQLookupLock(void) {
    static NSObject *lock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [NSObject new]; });
    return lock;
}

// The known map intentionally survives disappearance and browser teardown.
static NSDictionary<NSUUID *, NSString *> *AQKnownDevices;
static NSSet<NSUUID *> *AQAvailableUUIDs;
static NSMutableSet<NSUUID *> *AQNativeUUIDs, *AQAmbiguousUUIDs;
static BOOL AQUUIDInspectionFailed;

BOOL AQModernLookupUUID(NSUUID *uuid, NSString * __autoreleasing *deviceID) {
    if (deviceID) *deviceID = nil;
    if (![uuid isKindOfClass:NSUUID.class]) return NO;
    @synchronized (AQLookupLock()) {
        NSString *known = AQKnownDevices[uuid];
        if (!known) return NO;
        if (deviceID && !AQUUIDInspectionFailed && ![AQAmbiguousUUIDs containsObject:uuid] && [AQAvailableUUIDs containsObject:uuid]) *deviceID = known;
        return YES;
    }
}

FOUNDATION_EXPORT BOOL AQBrowserOwnsUUID(NSUUID *uuid);
#import <Network/Network.h>
#import <dlfcn.h>
#import <string.h>

@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
@property(nonatomic, readonly) NSArray<NSDictionary *> *discoveredDevices;
- (void)startDiscovery;
- (void)stopDiscovery;
@end

@interface AQModernBrowser : NSObject
@property(nonatomic, weak) id browser;
@property(nonatomic, strong) dispatch_queue_t queue;
@property(nonatomic, strong) dispatch_queue_t publishQueue;
@property(nonatomic, weak) id resultHandler;
@property(nonatomic) BOOL running;
@property(nonatomic) BOOL ready;
@property(nonatomic) BOOL stateHandlerInstalled;
@property(nonatomic) NSUInteger stateHandlerRegistrations;
@property(nonatomic) uint64_t epoch;
@property(nonatomic) BOOL needsReset;
// Only accessed on the browser's serial callback queue.
@property(nonatomic, strong) NSMutableDictionary<NSString *, NSDictionary *> *published;
@property(nonatomic) uint64_t resultRevision;
@property(nonatomic) uint64_t handlerGeneration;
@end
@implementation AQModernBrowser
@end

static NSMapTable<id, AQModernBrowser *> *AQBrowsers;
static NSMutableDictionary<NSString *, NSUUID *> *AQDeviceUUIDs;
static NSMutableDictionary<NSString *, NSMutableDictionary *> *AQPins;
static NSArray<NSDictionary *> *AQSnapshot;
static BOOL AQSelectionReady;
static BOOL AQMetadataReady;
static BOOL AQDiscoveryStarted;
static BOOL AQInstalled;
static BOOL AQHookAttempted;
// shortcut: at most 2048 tombstones per process; revisit bounded retention after safe selection teardown is verified.
static const NSUInteger AQMaxKnownUUIDs = 2048;

static nw_browse_descriptor_t (*AQCopyDescriptor)(nw_browser_t) __attribute__((ns_returns_retained));
static uint32_t (*AQDescriptorType)(nw_browse_descriptor_t);
static void (*AQSetStateHandler)(nw_browser_t, nw_browser_state_changed_handler_t);
static const char *(*AQApplicationName)(nw_browse_descriptor_t);
static nw_endpoint_t (*AQCreateApplicationEndpoint)(const char *, const uint8_t *) __attribute__((ns_returns_retained));
static nw_browse_result_t (*AQCreateBrowseResult)(nw_endpoint_t) __attribute__((ns_returns_retained));
static nw_txt_record_t (*AQCreateTXT)(void) __attribute__((ns_returns_retained));
static bool (*AQSetTXTKey)(nw_txt_record_t, const char *, const uint8_t *, size_t);
static void (*AQSetEndpointTXT)(nw_endpoint_t, nw_txt_record_t);
static void (*AQSetResultTXT)(nw_browse_result_t, nw_txt_record_t);
static void (*AQSetName)(nw_endpoint_t, const char *);
static void (*AQSetModel)(nw_endpoint_t, const char *);
static nw_endpoint_t (*AQCopyResultEndpoint)(nw_browse_result_t) __attribute__((ns_returns_retained));
static nw_endpoint_type_t (*AQEndpointType)(nw_endpoint_t);
static void (*AQGetServiceIdentifier)(nw_endpoint_t, uint8_t *);
#if AQ_MODERN_NATIVE_MOCK
static BOOL (*AQMockNativeIdentifier)(nw_browse_result_t, NSUUID **);
#endif

static BOOL AQInspectNativeResult(nw_browse_result_t result, NSUUID **uuid) {
    if (!result) return YES;
#if AQ_MODERN_NATIVE_MOCK
    if (AQMockNativeIdentifier) return AQMockNativeIdentifier(result, uuid);
    return YES;
#else
    nw_endpoint_t endpoint = AQCopyResultEndpoint ? AQCopyResultEndpoint(result) : nil;
    if (!endpoint || !AQEndpointType || (int)AQEndpointType(endpoint) != 6 || !AQGetServiceIdentifier) return NO;
    uuid_t bytes = {0};
    AQGetServiceIdentifier(endpoint, bytes);
    *uuid = [[NSUUID alloc] initWithUUIDBytes:bytes];
    return *uuid != nil;
#endif
}
static void AQRefresh(void);
static void AQRecordNativeResult(nw_browse_result_t result) {
    if (!result) return;
    NSUUID *uuid = nil;
    BOOL inspectable = AQInspectNativeResult(result, &uuid);
    BOOL refresh = NO;
    @synchronized (AQLookupLock()) {
        if (!inspectable || (uuid && AQNativeUUIDs.count >= 4096 && ![AQNativeUUIDs containsObject:uuid])) {
            if (!AQUUIDInspectionFailed) { AQUUIDInspectionFailed = YES; refresh = YES; }
        } else if (uuid) {
            if (!AQNativeUUIDs) AQNativeUUIDs = [NSMutableSet set];
            [AQNativeUUIDs addObject:uuid];
            if (AQKnownDevices[uuid]) {
                if (!AQAmbiguousUUIDs) AQAmbiguousUUIDs = [NSMutableSet set];
                [AQAmbiguousUUIDs addObject:uuid];
                refresh = YES;
            }
        }
    }
    if (refresh) dispatch_async(dispatch_get_main_queue(), ^{ AQRefresh(); });
}


// iOS 17.0 21A329 isolated fixture corroborates +1 returns for both creators.
static nw_endpoint_t AQOwnedApplicationEndpoint(const char *service, const uuid_t uuid) {
    return AQCreateApplicationEndpoint ? AQCreateApplicationEndpoint(service, uuid) : nil;
}
static nw_browse_result_t AQOwnedBrowseResult(nw_endpoint_t endpoint) {
    return AQCreateBrowseResult ? AQCreateBrowseResult(endpoint) : nil;
}

#if AQ_MODERN_NATIVE_MOCK
static nw_browse_result_t (*AQMockBuildResult)(NSDictionary *);
#endif
static nw_browse_result_t AQBuildResult(NSDictionary *node) {
    NSUUID *uuid = node[@"uuid"];
    NSString *name = node[@"name"];
    if (![uuid isKindOfClass:NSUUID.class] || ![name isKindOfClass:NSString.class] || !name.length) return nil;
    const char *nameBytes = name.UTF8String;
    if (!nameBytes || strlen(nameBytes) != [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) return nil;
#if AQ_MODERN_NATIVE_MOCK
    if (AQMockBuildResult) return AQMockBuildResult(node);
#endif
    uuid_t bytes;
    [uuid getUUIDBytes:bytes];
    nw_endpoint_t endpoint = AQOwnedApplicationEndpoint("airdrop", bytes);
    if (!endpoint) return nil;
    AQSetName(endpoint, nameBytes);
    AQSetModel(endpoint, "Android");
    nw_txt_record_t endpointTXT = AQCreateTXT(), resultTXT = AQCreateTXT();
    NSString *revision = [node[@"revision"] description] ?: @"0";
    const char *revisionBytes = revision.UTF8String;
    // The metadata presentation kind renders our image without changing native peers.
    const uint8_t *relationship = (const uint8_t *)(AQMetadataReady ? "3" : "2");
    if (!endpointTXT || !resultTXT ||
        !AQSetTXTKey(endpointTXT, "deviceRelationship", relationship, 1) ||
        !AQSetTXTKey(resultTXT, "deviceRelationship", relationship, 1) ||
        !revisionBytes || !AQSetTXTKey(resultTXT, "aqRevision", (const uint8_t *)revisionBytes, strlen(revisionBytes))) return nil;
    AQSetEndpointTXT(endpoint, endpointTXT);
    nw_browse_result_t result = AQOwnedBrowseResult(endpoint);
    if (!result) return nil;
    AQSetResultTXT(result, resultTXT);
    return result;
}

static NSArray<AQModernBrowser *> *AQBrowserSnapshot(void) {
    @synchronized (AQLookupLock()) {
        return AQBrowsers.objectEnumerator.allObjects ?: @[];
    }
}

static AQModernBrowser *AQState(nw_browser_t browser, BOOL create) {
    if (!browser) return nil;
    @synchronized (AQLookupLock()) {
        AQModernBrowser *state = [AQBrowsers objectForKey:browser];
        if (state || !create) return state;
    }
    nw_browse_descriptor_t descriptor = AQCopyDescriptor(browser);
    // iOS 17.0 Network binary checks descriptor type 2 for application service.
    if (!descriptor || AQDescriptorType(descriptor) != 2) return nil;
    const char *service = AQApplicationName(descriptor);
    if (!service || strcmp(service, "airdrop")) return nil;
    @synchronized (AQLookupLock()) {
        AQModernBrowser *state = [AQBrowsers objectForKey:browser];
        if (!state) {
            state = [AQModernBrowser new];
            state.browser = browser;
            state.published = [NSMutableDictionary dictionary];
            [AQBrowsers setObject:state forKey:browser];
        }
        return state;
    }
}

static BOOL AQStillCurrent(AQModernBrowser *state, uint64_t epoch) {
    @synchronized (state) { return state.running && state.ready && state.epoch == epoch; }
}

static void AQPublishOnQueue(AQModernBrowser *state, NSArray<NSDictionary *> *nodes, uint64_t epoch, BOOL removeOnly) {
    dispatch_queue_t queue;
    @synchronized (state) { queue = state.publishQueue; }
    if (!queue) return;
    dispatch_async(queue, ^{
        nw_browser_browse_results_changed_handler_t handler;
        BOOL reset;
        @synchronized (state) {
            if (!state.running || !state.ready || state.epoch != epoch) return;
            handler = state.resultHandler;
            reset = state.needsReset;
            state.needsReset = NO;
        }
        if (!handler) return;
        NSMutableDictionary<NSString *, NSDictionary *> *desired = [NSMutableDictionary dictionary];
        if (!removeOnly) for (NSDictionary *node in nodes) desired[node[@"id"]] = node;
        NSMutableDictionary *published = state.published;
        for (NSString *key in [published.allKeys copy]) {
            if (!reset && desired[key]) continue;
            NSDictionary *old = published[key];
            if (!AQStillCurrent(state, epoch)) return;
            ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))handler)(old[@"result"], nil, true);
            [published removeObjectForKey:key];
        }
        for (NSString *key in desired) {
            NSDictionary *node = desired[key], *old = published[key];
            if (old && ![old[@"uuid"] isEqual:node[@"uuid"]]) {
                if (!AQStillCurrent(state, epoch)) return;
                ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))handler)(old[@"result"], nil, true);
                [published removeObjectForKey:key];
                old = nil;
            }
            if ([old[@"name"] isEqual:node[@"name"]]) continue;
            // Network's iOS 17 change detection compares result TXT and interfaces,
            // not endpoint name. A per-browser revision makes a rename observable.
            if (state.resultRevision == UINT64_MAX) continue;
            NSMutableDictionary *revisedNode = [node mutableCopy];
            revisedNode[@"revision"] = @(++state.resultRevision);
            nw_browse_result_t result = AQBuildResult(revisedNode);
            if (!result) continue;
            if (!AQStillCurrent(state, epoch)) return;
            ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))handler)(old[@"result"], result, true);
            published[key] = @{@"name": node[@"name"], @"uuid": node[@"uuid"], @"result": result};
        }
    });
}

static void AQRefresh(void) {
    NSCAssert(NSThread.isMainThread, @"modern browser refresh must run on main");
    NSArray<AQModernBrowser *> *states = AQBrowserSnapshot();
    BOOL shouldDiscover = NO, hasRunningBrowser = NO;
    NSUInteger runningCount = 0, readyCount = 0;
    for (AQModernBrowser *state in states) @synchronized (state) {
        if (state.running) { hasRunningBrowser = YES; runningCount++; }
        if (state.running && state.ready) readyCount++;
        if (state.running && state.ready && state.queue && state.resultHandler && AQSelectionReady) shouldDiscover = YES;
    }
    @synchronized (AQLookupLock()) { if (AQUUIDInspectionFailed) shouldDiscover = NO; }
    if (!hasRunningBrowser || !AQSelectionReady) [AQPins removeAllObjects];
    AQNearbyBridge *bridge = (shouldDiscover || AQDiscoveryStarted) ? [NSClassFromString(@"AQNearbyBridge") shared] : nil;
    if (!bridge) shouldDiscover = NO;
    if (shouldDiscover && !AQDiscoveryStarted) {
        AQDiscoveryStarted = YES;
        [bridge startDiscovery];
        AQSnapshot = bridge.discoveredDevices;
    } else if (!shouldDiscover && AQDiscoveryStarted) {
        AQDiscoveryStarted = NO;
        [bridge stopDiscovery];
        AQSnapshot = nil;
    }
    NSMutableArray *nodes = [NSMutableArray array];
    NSMutableSet *available = [NSMutableSet set];
    NSMutableSet *availableUUIDs = [NSMutableSet set];
    for (id item in AQSnapshot ?: @[]) {
        if (![item isKindOfClass:NSDictionary.class]) continue;
        NSString *deviceID = item[@"id"], *name = item[@"name"];
        if (![deviceID isKindOfClass:NSString.class] || !deviceID.length || deviceID.length > 256 ||
            ![name isKindOfClass:NSString.class] || !name.length || name.length > 256 || [available containsObject:deviceID]) continue;
        NSUUID *uuid = AQDeviceUUIDs[deviceID];
        BOOL ambiguous;
        @synchronized (AQLookupLock()) { ambiguous = uuid && [AQAmbiguousUUIDs containsObject:uuid]; }
        if (ambiguous) continue;
        NSMutableDictionary *pinned = AQPins[deviceID];
        // A reappearing ID may refer to a different peer; do not reactivate a pinned UUID.
        if (pinned && ![pinned[@"uuid"] isEqual:uuid]) continue;
        if (!uuid) {
            @synchronized (AQLookupLock()) {
                if (AQKnownDevices.count >= AQMaxKnownUUIDs) continue;
                for (NSUInteger attempt = 0; attempt < 4; attempt++) {
                    NSUUID *candidate = NSUUID.UUID;
                    if (!AQKnownDevices[candidate] && ![AQNativeUUIDs containsObject:candidate] && !AQBrowserOwnsUUID(candidate)) { uuid = candidate; break; }
                }
                if (!uuid) continue;
                NSMutableDictionary *known = [AQKnownDevices mutableCopy] ?: [NSMutableDictionary dictionary];
                known[uuid] = [deviceID copy];
                AQKnownDevices = [known copy];
            }
            AQDeviceUUIDs[[deviceID copy]] = uuid;
        }
        [available addObject:deviceID];
        [availableUUIDs addObject:uuid];
        if (pinned) pinned[@"name"] = [name copy];
        NSString *displayName = pinned[@"status"] ? [NSString stringWithFormat:@"%@ · %@", pinned[@"status"], name] : pinned[@"pin"] ? [NSString stringWithFormat:@"%@ · %@", pinned[@"pin"], name] : name;
        [nodes addObject:@{@"id": [deviceID copy], @"name": displayName, @"uuid": uuid}];
    }
    // Keep an in-flight reservation visible without making a vanished UUID selectable.
    for (NSString *deviceID in AQPins) {
        if ([available containsObject:deviceID]) continue;
        NSDictionary *pinned = AQPins[deviceID];
        BOOL ambiguous;
        @synchronized (AQLookupLock()) { ambiguous = [AQAmbiguousUUIDs containsObject:pinned[@"uuid"]]; }
        if (ambiguous) continue;
        NSString *displayName = pinned[@"status"] ? [NSString stringWithFormat:@"%@ · %@", pinned[@"status"], pinned[@"name"]] : pinned[@"pin"] ? [NSString stringWithFormat:@"%@ · %@", pinned[@"pin"], pinned[@"name"]] : pinned[@"name"];
        [nodes addObject:@{@"id": deviceID, @"name": displayName, @"uuid": pinned[@"uuid"]}];
    }
    for (NSString *deviceID in [AQDeviceUUIDs.allKeys copy]) {
        if (![available containsObject:deviceID]) [AQDeviceUUIDs removeObjectForKey:deviceID];
    }
    @synchronized (AQLookupLock()) { AQAvailableUUIDs = shouldDiscover ? [availableUUIDs copy] : [NSSet set]; }
    NSLog(@"AirQuick: modern discovery running=%lu ready=%lu candidates=%lu", (unsigned long)runningCount, (unsigned long)readyCount, (unsigned long)nodes.count);
    for (AQModernBrowser *state in states) {
        uint64_t epoch;
        BOOL ready;
        @synchronized (state) { epoch = state.epoch; ready = state.running && state.ready; }
        if (ready) AQPublishOnQueue(state, nodes, epoch, !shouldDiscover);
    }
}

%group AQModernQueue
%hookf(void, nw_browser_set_queue, nw_browser_t browser, dispatch_queue_t queue) {
    AQModernBrowser *state = AQState(browser, YES);
    if (state && queue) {
        NSLog(@"AirQuick: modern browser queue registered");
        dispatch_queue_t serial = dispatch_queue_create("dev.airquick.modern.publish", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(serial, queue);
        @synchronized (state) {
            state.queue = queue;
            state.publishQueue = serial;
            state.epoch++;
        }
    }
    %orig;
}
static BOOL AQInstallQueueHook(void *entry) {
    %init(AQModernQueue, nw_browser_set_queue = entry);
    return &%orig != NULL;
}
%end

%group AQModernResult
%hookf(void, nw_browser_set_browse_results_changed_handler, nw_browser_t browser, nw_browser_browse_results_changed_handler_t handler) {
    AQModernBrowser *state = AQState(browser, YES);
    if (!state) {
        %orig;
        return;
    }
    nw_browser_browse_results_changed_handler_t copied = [handler copy];
    __block uint64_t generation;
    @synchronized (state) {
        if (state.running) { state.needsReset = YES; state.epoch++; }
        state.resultHandler = copied;
        generation = ++state.handlerGeneration;
    }
    // Serialize native and synthetic deltas on the same target queue.
    __weak AQModernBrowser *weakState = state;
    nw_browser_browse_results_changed_handler_t forwarding = nil;
    if (copied) forwarding = ^(nw_browse_result_t old, nw_browse_result_t next, bool complete) {
        AQModernBrowser *live = weakState;
        dispatch_queue_t serial;
        @synchronized (live) { serial = live.publishQueue; }
        dispatch_block_t deliver = ^{
            AQModernBrowser *current = weakState;
            BOOL valid;
            @synchronized (current) { valid = current && current.handlerGeneration == generation && current.publishQueue == serial; }
            if (valid) {
                AQRecordNativeResult(old);
                AQRecordNativeResult(next);
                copied(old, next, complete);
            }
        };
        if (serial) dispatch_async(serial, deliver);
        else deliver();
    };
    %orig(browser, forwarding);
    dispatch_async(dispatch_get_main_queue(), ^{ AQRefresh(); });
}
static BOOL AQInstallResultHook(void *entry) {
    %init(AQModernResult, nw_browser_set_browse_results_changed_handler = entry);
    return &%orig != NULL;
}
%end

%group AQModernState
%hookf(void, nw_browser_set_state_changed_handler, nw_browser_t browser, nw_browser_state_changed_handler_t handler) {
    AQModernBrowser *state = AQState(browser, YES);
    if (!state) {
        %orig;
        return;
    }
    NSUInteger registrations;
    @synchronized (state) {
        state.stateHandlerInstalled = YES;
        registrations = ++state.stateHandlerRegistrations;
    }
    NSLog(@"AirQuick: modern browser state handler registrations=%lu", (unsigned long)registrations);
    __weak AQModernBrowser *weakState = state;
    nw_browser_state_changed_handler_t copied = [handler copy];
    nw_browser_state_changed_handler_t forwarding = ^(nw_browser_state_t value, nw_error_t error) {
        if (copied) copied(value, error);
        NSLog(@"AirQuick: modern browser state=%d", (int)value);
        AQModernBrowser *live = weakState;
        if (!live) return;
        @synchronized (live) {
            if (!live.running) return;
            if (live.ready && value != nw_browser_state_ready) live.needsReset = YES;
            live.ready = value == nw_browser_state_ready;
            live.epoch++;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ AQRefresh(); });
    };
    %orig(browser, forwarding);
}
static BOOL AQInstallStateHook(void *entry) {
    AQSetStateHandler = (__typeof__(AQSetStateHandler))entry;
    %init(AQModernState, nw_browser_set_state_changed_handler = entry);
    return &%orig != NULL;
}
%end

%group AQModernStart
%hookf(void, nw_browser_start, nw_browser_t browser) {
    AQModernBrowser *state = AQState(browser, YES);
    if (state) {
        BOOL needsStateHandler;
        @synchronized (state) {
            needsStateHandler = !state.stateHandlerInstalled;
            state.running = YES; state.ready = NO; state.epoch++;
        }
        if (needsStateHandler) AQSetStateHandler(browser, nil);
        NSLog(@"AirQuick: modern browser start");
    }
    %orig;
}
static BOOL AQInstallStartHook(void *entry) {
    %init(AQModernStart, nw_browser_start = entry);
    return &%orig != NULL;
}
%end

%group AQModernCancel
%hookf(void, nw_browser_cancel, nw_browser_t browser) {
    AQModernBrowser *state = AQState(browser, NO);
    if (state) {
        @synchronized (state) { state.running = NO; state.ready = NO; state.epoch++; state.handlerGeneration++; }
        NSLog(@"AirQuick: modern browser cancel");
    }
    %orig;
    if (state) {
        @synchronized (AQLookupLock()) { [AQBrowsers removeObjectForKey:browser]; }
        dispatch_async(dispatch_get_main_queue(), ^{ AQRefresh(); });
    }
}
static BOOL AQInstallCancelHook(void *entry) {
    %init(AQModernCancel, nw_browser_cancel = entry);
    return &%orig != NULL;
}
%end

BOOL AQInstallModernDiscovery(void) {
    if (!NSThread.isMainThread) return NO;
    if (AQInstalled) return YES;
    if (AQHookAttempted) return NO;
    if (![NSProcessInfo.processInfo.processName isEqualToString:@"AirDrop"]) return NO;
    if (!NSClassFromString(@"AQNearbyBridge")) return NO;
    MSImageRef network = MSGetImageByName("/System/Library/Frameworks/Network.framework/Network");
    if (!network) return NO;
    void *setQueue = MSFindSymbol(network, "_nw_browser_set_queue");
    void *setResult = MSFindSymbol(network, "_nw_browser_set_browse_results_changed_handler");
    void *setState = MSFindSymbol(network, "_nw_browser_set_state_changed_handler");
    void *start = MSFindSymbol(network, "_nw_browser_start");
    void *cancel = MSFindSymbol(network, "_nw_browser_cancel");
    AQCopyDescriptor = (__typeof__(AQCopyDescriptor))dlsym(RTLD_DEFAULT, "nw_browser_copy_browse_descriptor");
    AQDescriptorType = (__typeof__(AQDescriptorType))dlsym(RTLD_DEFAULT, "nw_browse_descriptor_get_type");
    AQApplicationName = (__typeof__(AQApplicationName))dlsym(RTLD_DEFAULT, "nw_browse_descriptor_get_application_service_name");
    AQCreateApplicationEndpoint = (__typeof__(AQCreateApplicationEndpoint))dlsym(RTLD_DEFAULT, "nw_endpoint_create_application_service");
    AQCreateBrowseResult = (__typeof__(AQCreateBrowseResult))dlsym(RTLD_DEFAULT, "nw_browse_result_create");
    AQCreateTXT = (__typeof__(AQCreateTXT))dlsym(RTLD_DEFAULT, "nw_txt_record_create_dictionary");
    AQSetTXTKey = (__typeof__(AQSetTXTKey))dlsym(RTLD_DEFAULT, "nw_txt_record_set_key");
    AQSetEndpointTXT = (__typeof__(AQSetEndpointTXT))dlsym(RTLD_DEFAULT, "nw_endpoint_set_txt_record");
    AQSetResultTXT = (__typeof__(AQSetResultTXT))dlsym(RTLD_DEFAULT, "nw_browse_result_set_txt_record_object");
    AQSetName = (__typeof__(AQSetName))dlsym(RTLD_DEFAULT, "nw_endpoint_set_device_name");
    AQSetModel = (__typeof__(AQSetModel))dlsym(RTLD_DEFAULT, "nw_endpoint_set_device_model");
    AQCopyResultEndpoint = (__typeof__(AQCopyResultEndpoint))dlsym(RTLD_DEFAULT, "nw_browse_result_copy_endpoint");
    AQEndpointType = (__typeof__(AQEndpointType))dlsym(RTLD_DEFAULT, "nw_endpoint_get_type");
    AQGetServiceIdentifier = (__typeof__(AQGetServiceIdentifier))dlsym(RTLD_DEFAULT, "nw_endpoint_get_service_identifier");
    if (!setQueue || !setResult || !setState || !start || !cancel || !AQCopyDescriptor || !AQDescriptorType ||
        !AQApplicationName || !AQCreateApplicationEndpoint || !AQCreateBrowseResult || !AQCreateTXT || !AQSetTXTKey ||
        !AQCopyResultEndpoint || !AQEndpointType || !AQGetServiceIdentifier || !AQSetEndpointTXT || !AQSetResultTXT || !AQSetName || !AQSetModel) return NO;
    uuid_t probeID = {0x41,0x51,0x71,0x75,0x69,0x63,0x4b,0x31,0x81,0x20,0x11,0x12,0x13,0x14,0x15,0x16};
    nw_endpoint_t probe = AQOwnedApplicationEndpoint("airdrop", probeID);
    nw_browse_result_t probeResult = probe ? AQOwnedBrowseResult(probe) : nil;
    NSUUID *actualID = nil;
    if (!probeResult || !AQInspectNativeResult(probeResult, &actualID) ||
        ![actualID isEqual:[[NSUUID alloc] initWithUUIDBytes:probeID]]) return NO;
    AQMetadataReady = AQInstallEndpointMetadata();
    AQBrowsers = [NSMapTable weakToStrongObjectsMapTable];
    AQDeviceUUIDs = [NSMutableDictionary dictionary];
    AQPins = [NSMutableDictionary dictionary];
    [[NSNotificationCenter defaultCenter] addObserverForName:@"AQDevicesChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (!AQDiscoveryStarted) return;
        AQNearbyBridge *bridge = [NSClassFromString(@"AQNearbyBridge") shared];
        if (note.object != bridge || ![note.userInfo[@"devices"] isKindOfClass:NSArray.class]) return;
        AQSnapshot = bridge.discoveredDevices;
        AQRefresh();
    }];
    // Never retry a partially installed inline hook sequence in this process.
    AQHookAttempted = YES;
    // Preserve native results even when later hook installation fails.
    if (!AQInstallResultHook(setResult)) return NO;
    if (!AQInstallQueueHook(setQueue)) return NO;
    if (!AQInstallStateHook(setState)) return NO;
    if (!AQInstallStartHook(start)) return NO;
    if (!AQInstallCancelHook(cancel)) return NO;
    AQInstalled = YES;
    return YES;
}

BOOL AQModernDiscoveryReserve(NSString *deviceID, NSUUID *uuid, NSString *transferID) {
    if (!NSThread.isMainThread || !AQInstalled || ![deviceID isKindOfClass:NSString.class] || !deviceID.length ||
        ![uuid isKindOfClass:NSUUID.class] || ![transferID isKindOfClass:NSString.class] || !transferID.length) return NO;
    NSDictionary *existing = AQPins[deviceID];
    if (existing) return [existing[@"uuid"] isEqual:uuid] && [existing[@"transferID"] isEqual:transferID];
    if (![AQDeviceUUIDs[deviceID] isEqual:uuid]) return NO;
    @synchronized (AQLookupLock()) {
        if (![AQAvailableUUIDs containsObject:uuid]) return NO;
    }
    NSString *name = nil;
    for (NSDictionary *item in AQSnapshot) {
        if ([item isKindOfClass:NSDictionary.class] && [item[@"id"] isEqual:deviceID] &&
            [item[@"name"] isKindOfClass:NSString.class]) { name = item[@"name"]; break; }
    }
    if (!name.length) return NO;
    AQPins[[deviceID copy]] = [@{@"uuid": uuid, @"name": [name copy], @"transferID": [transferID copy]} mutableCopy];
    return YES;
}

BOOL AQModernDiscoverySetPIN(NSString *deviceID, NSString *transferID, NSString *pin) {
    if (!NSThread.isMainThread || !AQInstalled || ![deviceID isKindOfClass:NSString.class] ||
        ![transferID isKindOfClass:NSString.class] || !transferID.length) return NO;
    NSMutableDictionary *reservation = AQPins[deviceID];
    if (!reservation || ![reservation[@"transferID"] isEqual:transferID]) return NO;
    if (!pin) {
        [AQPins removeObjectForKey:deviceID];
    } else {
        if (![pin isKindOfClass:NSString.class] || pin.length != 4) return NO;
        for (NSUInteger i = 0; i < 4; i++) {
            unichar ch = [pin characterAtIndex:i];
            if (ch < '0' || ch > '9') return NO;
        }
        reservation[@"pin"] = [pin copy];
        [reservation removeObjectForKey:@"status"];
    }
    AQRefresh();
    return YES;
}

BOOL AQModernDiscoverySetStatus(NSUUID *uuid, NSString *status) {
    if (!NSThread.isMainThread || !AQInstalled || !uuid || ![status isKindOfClass:NSString.class] || status.length > 128) return NO;
    for (NSString *deviceID in AQPins) {
        NSMutableDictionary *pin = AQPins[deviceID];
        if ([pin[@"uuid"] isEqual:uuid]) { pin[@"status"] = [status copy]; AQRefresh(); return YES; }
    }
    return NO;
}

void AQModernDiscoverySetSelectionReady(BOOL ready) {
    if (!NSThread.isMainThread) return;
    if (!AQInstalled) return;
    AQSelectionReady = ready;
    AQRefresh();
}
