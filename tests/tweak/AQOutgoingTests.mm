#import "Tweak.inc"
#import "AQNativeNodeFixture.h"

// Exercise the Logos-generated implementations and original-call slots.
#define AQSetAvailableNodes _logos_method$AQControllerNodes$AQAirDropController$setAvailableNodes$
#define AQActivate _logos_method$AQControllerNodes$AQAirDropController$activateWithBundleID$
#define originalActivate _logos_orig$AQControllerNodes$AQAirDropController$activateWithBundleID$
#define AQInvalidate _logos_method$AQControllerNodes$AQAirDropController$invalidate
#define originalInvalidate _logos_orig$AQControllerNodes$AQAirDropController$invalidate
#define AQSend _logos_method$AQControllerSend$AQAirDropController$send$to$itemPreviewData$requestSource$
#define originalSend _logos_orig$AQControllerSend$AQAirDropController$send$to$itemPreviewData$requestSource$
#define AQCancelNode _logos_method$AQSessionCancellation$AQShareSheetSession$cancelAirDropForNode$
#define originalCancelNode _logos_orig$AQSessionCancellation$AQShareSheetSession$cancelAirDropForNode$
#define AQCancel AQTestCancelController

@interface AQAirDropNode ()
@property(nonatomic, strong) id node;
@end
static NSUInteger installedControllerHooks;
static BOOL missingControllerOriginal;
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP, IMP *original) {
    installedControllerHooks++;
    if (original) *original = missingControllerOriginal ? NULL : method_getImplementation(class_getInstanceMethod(cls, selector));
}
#if AQ_MODERN_INTEGRATION
@interface AQControllerGateFixture : NSObject @end
@implementation AQControllerGateFixture
- (void)send:(id)a to:(id)b itemPreviewData:(id)c requestSource:(id)d {}
@end
@interface AQBadControllerGateFixture : NSObject @end
@implementation AQBadControllerGateFixture
- (void)send:(NSInteger)a to:(id)b itemPreviewData:(id)c requestSource:(id)d {}
@end
#endif
static NSUInteger starts, stops, invalidations, cancels, originalNodeCancels, originalControllerCancels, updates, sends;
static NSUInteger originalControllerSends, originalActivations;
static void AQTestActivate(id, SEL, id) { originalActivations++; }
static void AQTestCancelController(AQAirDropController *, SEL) { originalControllerCancels++; }
static void AQTestNativeNodes(id receiver, SEL, NSArray *nodes) { ((AQAirDropController *)receiver).availableNodes = nodes; }
static NSString *cancelledID;
static AQAirDropUpdate *lastUpdate;
static BOOL emulateNativeWaitSuppression;
static NSInteger previousNativeState;
static NSString *nativeVisibleName;
@implementation AQNearbyBridge
+ (instancetype)shared { static AQNearbyBridge *bridge; static dispatch_once_t once; dispatch_once(&once, ^{ bridge = [AQNearbyBridge new]; }); return bridge; }
- (void)startDiscovery { starts++; } - (void)stopDiscovery { stops++; }
- (void)sendToDevice:(NSString *)device urls:(NSArray<NSURL *> *)urls identifier:(NSString *)identifier { sends++; }
- (void)cancelTransfer:(NSString *)identifier { cancels++; cancelledID = identifier; }
@end
@implementation AQAirDropNode
- (CGImageRef)displayIcon { return AQFixtureDisplayIcon(self); }
- (void)setDisplayIcon:(CGImageRef)image { AQFixtureSetDisplayIcon(self, image); }
#if !AQ_TEST_NODE_ENDPOINT_UUID
@dynamic endpointUUID;
#endif
- (NSUInteger)hash { return AQFixtureNativeHash(self.node); }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:AQAirDropNode.class] && self.node == [other node]; }
@end
@interface SFAirDropNode : AQAirDropNode @end
@implementation SFAirDropNode @end
@implementation AQAirDropUpdate
- (instancetype)initWithSessionID:(NSString *)sessionID realName:(NSString *)name { return [super init]; }
@end
@interface SDShareSheetAirDropTransferUpdate : AQAirDropUpdate @end
@implementation SDShareSheetAirDropTransferUpdate @end
@implementation AQAirDropController
- (void)send:(id)items to:(id)target itemPreviewData:(id)preview requestSource:(id)source {}
- (instancetype)init { if ((self = [super init])) _queue = dispatch_queue_create("test.controller", DISPATCH_QUEUE_SERIAL); return self; }
- (id)transferUpdateChangedHandler { return ^(AQAirDropUpdate *update) {
    if (emulateNativeWaitSuppression && update.state == 3 && previousNativeState == 3) return;
    previousNativeState = update.state;
    nativeVisibleName = ((AQAirDropNode *)self.availableNodes.firstObject).displayName;
    lastUpdate = update; updates++;
}; }
@end
static void AQTestInvalidate(id, SEL) { invalidations++; }
static void AQTestOriginalSend(id, SEL, id, id, id, id) { originalControllerSends++; }
static void AQTestCancelNode(id, SEL, id) { originalNodeCancels++; }
static void drainMain(void) { [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]]; }
int main() { @autoreleasepool {
#if AQ_MODERN_INTEGRATION
    NSCAssert(!AQInstallControllerSendGate(Nil) && !AQInstallControllerSendGate(AQBadControllerGateFixture.class) && installedControllerHooks == 0, @"missing and incompatible controller selectors are not hooked");
    originalSend = NULL;
    NSCAssert(AQInstallControllerSendGate(AQControllerGateFixture.class) && installedControllerHooks == 1 && originalSend, @"send gate installs without display classes");
    NSCAssert([[AQControllerGateFixture new] respondsToSelector:@selector(aq_outgoingState)], @"send-only installation includes its state accessor");
    Class observedController = objc_allocateClassPair(NSObject.class, "AQObservedControllerEncoding", 0);
    SEL sendSelector = @selector(send:to:itemPreviewData:requestSource:);
    IMP fixtureIMP = method_getImplementation(class_getInstanceMethod(AQControllerGateFixture.class, sendSelector));
    NSCAssert(observedController && class_addMethod(observedController, sendSelector, fixtureIMP, "v48@0:8@16@24@32@40"), @"observed iOS 17 signature fixture");
    objc_registerClassPair(observedController); originalSend = NULL;
    NSCAssert(AQInstallControllerSendGate(observedController) && installedControllerHooks == 2, @"observed iOS 17 encoding is accepted");
    missingControllerOriginal = YES;
    NSCAssert(!AQInstallControllerSendGate(AQControllerGateFixture.class), @"missing original keeps the controller gate closed");
    missingControllerOriginal = NO;
#endif
    AQInstallControllerNodeHooks(AQAirDropController.class);
    AQAirDropController *propertyProbe = [AQAirDropController new];
    propertyProbe.aq_outgoingState = [AQOutgoingState new];
    NSCAssert(propertyProbe.aq_outgoingState && ![AQAirDropController new].aq_outgoingState, @"Logos stores retained per-controller state");
    NSCAssert(AQInstallControllerSendGate(AQAirDropController.class), @"send gate reuses state installed by display hooks");
    NSCAssert(originalSetAvailableNodes == (void (*)(id, SEL, NSArray *))method_getImplementation(class_getInstanceMethod(AQAirDropController.class, @selector(setAvailableNodes:))), @"native setter is captured before the first publication");
    _logos_orig$AQControllerNodes$AQAirDropController$setAvailableNodes$ = AQTestNativeNodes;
    originalSend = AQTestOriginalSend;
    originalActivate = AQTestActivate;
    originalInvalidate = AQTestInvalidate;
    AQAirDropController *unowned = [AQAirDropController new];
    AQSend(unowned, NULL, nil, nil, nil, nil);
    NSCAssert(originalControllerSends == 1, @"unmanaged native controller preserves fallback");
    AQOutgoingState *inactive = [AQOutgoingState new];
    inactive.controller = unowned; inactive.active = YES;
    unowned.aq_outgoingState = inactive;
    AQInvalidate(unowned, NULL);
    NSCAssert(!inactive.active, @"controller invalidated before stale selection");
    AQSend(unowned, NULL, nil, nil, nil, nil);
    NSCAssert(originalControllerSends == 2, @"inactive native controller preserves fallback");
    AQAirDropController *controller = [AQAirDropController new];
    AQOutgoingState *state = [AQOutgoingState new];
    state.controller = controller; state.active = YES;
    state.nodes = [NSMutableDictionary dictionary]; state.deviceIDs = [NSMutableDictionary dictionary];
    AQPublishDevices(state, @[@{ @"id": @"phone", @"name": @"Phone" }]);
    dispatch_sync(controller.queue, ^{});
    AQAirDropNode *node = controller.availableNodes.firstObject;
    NSCAssert([node respondsToSelector:@selector(setEndpointUUID:)] == (BOOL)AQ_TEST_NODE_ENDPOINT_UUID, @"fixture covers the real presence or absence of the optional setter");
#if AQ_TEST_NODE_ENDPOINT_UUID
    NSCAssert([node.endpointUUID isEqual:node.nodeIdentifier], @"available endpoint UUID receives the same identity");
#endif
    NSCAssert(node && [node.transportBundleID isEqual:@"com.apple.UIKit.activity.AirDrop"], @"native node");
    NSCAssert(AQFixtureDisplayIcon(node) && CGImageGetWidth(AQFixtureDisplayIcon(node)) == 180, @"controller publishes a renderable icon");
    id backing = node.node;
    NSUUID *identity = node.nodeIdentifier;
    NSUInteger hash = node.hash;
    state.transferID = @"transfer"; state.transferDevice = @"phone"; state.transferName = @"Phone"; state.pin = @"6514";
    AQPublishDevices(state, @[@{ @"id": @"phone", @"name": @"Phone" }, @{ @"id": @"other", @"name": @"Phone" }]);
    dispatch_sync(controller.queue, ^{});
    NSCAssert([state.nodes[@"phone"].displayName isEqual:@"Phone · 6514"] && [state.nodes[@"other"].displayName isEqual:@"Phone"], @"PIN belongs to the device ID, not a shared display name");
    NSMutableSet *selectedNodes = [NSMutableSet setWithArray:controller.availableNodes];
    NSCAssert(selectedNodes.count == 2 && ![node isEqual:state.nodes[@"other"]] && ![state.nodes[@"other"] isEqual:node], @"same-name controller peers remain distinct in a native selection set");
    AQPublishDevices(state, @[@{@"id": @"other", @"name": @"Phone"}, @{@"id": @"phone", @"name": @"Renamed"}]);
    dispatch_sync(controller.queue, ^{});
    NSCAssert(controller.availableNodes.lastObject == node && node.node == backing && node.nodeIdentifier == identity && node.hash == hash &&
              [node.realName isEqual:@"Renamed"] && [selectedNodes containsObject:node], @"controller rename and reorder do not mutate the backing hash");
    AQPublishDevices(state, @[@{@"id": @"phone", @"name": @"Phone"}, @{@"id": @"other", @"name": @"Phone"}]);
    dispatch_sync(controller.queue, ^{});
    const double fractions[] = {0, 0.25, 1, -1, 1.5, NAN, INFINITY, -INFINITY};
    const double percentages[] = {0, 25, 100, 0, 100, 0, 0, 0};
    for (NSUInteger i = 0; i < sizeof(fractions) / sizeof(fractions[0]); i++) {
        AQPostUpdate(state, 2, fractions[i]);
        dispatch_sync(controller.queue, ^{});
        NSCAssert(lastUpdate && lastUpdate.state == 2 && fabs(lastUpdate.progress - percentages[i]) < 0.001, @"native progress uses bounded percentages");
    }
    AQPublishDevices(state, @[]);
    dispatch_sync(controller.queue, ^{});
    NSCAssert(controller.availableNodes.count == 1 && controller.availableNodes.firstObject == node, @"in-flight node remains");
    NSCAssert([node.displayName isEqual:@"Phone · 6514"] && !state.deviceIDs[node.nodeIdentifier], @"PIN remains while disappeared UUID is not selectable");
    AQPublishDevices(state, @[@{ @"id": @"phone", @"name": @"Phone" }]);
    dispatch_sync(controller.queue, ^{});
    NSCAssert(controller.availableNodes.count == 1 && controller.availableNodes.firstObject == node, @"rediscovery retains identity");
    state.transferID = nil; state.transferDevice = nil; state.pin = nil;
    AQPublishDevices(state, @[]);
    dispatch_sync(controller.queue, ^{});
    NSCAssert(controller.availableNodes.count == 0 && state.nodes.count == 0 && state.deviceIDs.count == 0, @"terminal node removed");

    // Native and QS share one list without confusing ownership or stale UUIDs.
    AQAirDropController *mixed = [AQAirDropController new];
    AQOutgoingState *mix = [AQOutgoingState new];
    mix.controller = mixed; mix.active = YES; mix.nodes = [NSMutableDictionary dictionary]; mix.deviceIDs = [NSMutableDictionary dictionary];
    mixed.aq_outgoingState = mix;
    originalSetAvailableNodes = AQTestNativeNodes;
    AQAirDropNode *apple = [SFAirDropNode new]; apple.nodeIdentifier = NSUUID.UUID; apple.node = @"native-apple";
    AQSetAvailableNodes(mixed, @selector(setAvailableNodes:), @[apple]);
    AQPublishDevices(mix, @[@{@"id": @"android", @"name": @"Android"}]);
    dispatch_sync(mixed.queue, ^{});
    NSCAssert(mixed.availableNodes.count == 2 && mixed.availableNodes.firstObject == apple, @"native and synthetic peers coexist");
    AQAirDropNode *android = mixed.availableNodes.lastObject; NSUUID *oldUUID = android.nodeIdentifier;
    AQSetAvailableNodes(mixed, @selector(setAvailableNodes:), nil);
    AQPublishDevices(mix, @[@{@"id": @"android", @"name": @"Android"}]); dispatch_sync(mixed.queue, ^{});
    NSCAssert(mixed.availableNodes.count == 1 && mixed.availableNodes.firstObject == android, @"nil native removal stays empty and preserves QS");
    AQSetAvailableNodes(mixed, @selector(setAvailableNodes:), @[apple]);
    AQPublishDevices(mix, @[]); dispatch_sync(mixed.queue, ^{});
    NSCAssert(mixed.availableNodes.count == 1 && mixed.availableNodes.firstObject == apple, @"QS removal preserves native");
    NSUInteger originalsBeforeStale = originalControllerSends;
    AQSend(mixed, NULL, nil, oldUUID, nil, nil);
    NSCAssert(originalControllerSends == originalsBeforeStale, @"removed synthetic UUID must not route to Apple");
    AQSend(mixed, NULL, nil, apple, nil, nil);
    NSCAssert(originalControllerSends == originalsBeforeStale + 1, @"native node routes to original");
    AQPublishDevices(mix, @[@{@"id": @"android", @"name": @"Android"}]); dispatch_sync(mixed.queue, ^{});
    AQAirDropNode *replacement = mixed.availableNodes.lastObject;
    NSCAssert(![replacement.nodeIdentifier isEqual:oldUUID], @"rediscovery changes synthetic identity");
    AQAirDropNode *collision = [SFAirDropNode new]; collision.nodeIdentifier = replacement.nodeIdentifier; collision.node = @"native-collision";
    AQSetAvailableNodes(mixed, @selector(setAvailableNodes:), @[collision]);
    NSCAssert(mixed.availableNodes.count == 1 && mixed.availableNodes.firstObject == collision, @"UUID collision hides synthetic node");
    originalsBeforeStale = originalControllerSends;
    AQSend(mixed, NULL, nil, collision, nil, nil);
    NSCAssert(originalControllerSends == originalsBeforeStale && !mix.transferID, @"ambiguous UUID fails closed");
    originalSetAvailableNodes = NULL;

    AQTransfers = [NSMutableDictionary dictionary];
    NSArray *statuses = @[@"connecting", @"waiting", @"sending", @"finished", @"failed"];
    const NSInteger nativeStates[] = {0, 3, 7, 9, 10};
    for (NSUInteger i = 0; i < statuses.count; i++) {
        state.transferID = @"state-test";
        state.pin = @"6514";
        AQTransfers[state.transferID] = state;
        NSUInteger before = updates;
        AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": state.transferID, @"state": statuses[i], @"progress": @0.25});
        dispatch_sync(controller.queue, ^{});
        if (!nativeStates[i]) NSCAssert(updates == before, @"connecting does not preempt PIN waiting update");
        else NSCAssert(updates == before + 1 && lastUpdate.state == nativeStates[i] && lastUpdate.progress == 25, @"native state mapping");
    }
    // Model native sharingd's duplicate-Waiting suppression and same-object transfer node.
    AQDevices = @[@{ @"id": @"phone", @"name": @"Phone" }];
    state.transferID = @"pin-test"; state.transferDevice = @"phone"; state.transferName = @"Phone"; state.pin = nil;
    AQTransfers[state.transferID] = state;
    AQPublishDevices(state, AQDevices); dispatch_sync(controller.queue, ^{});
    emulateNativeWaitSuppression = YES; previousNativeState = 0; nativeVisibleName = nil;
    NSUInteger beforePIN = updates;
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": @"pin-test", @"state": @"connecting"});
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": @"pin-test", @"state": @"waiting"});
    dispatch_sync(controller.queue, ^{});
    NSCAssert(updates == beforePIN, @"empty waiting does not consume first native Waiting");
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": @"pin-test", @"state": @"waiting", @"pin": @"6514"});
    dispatch_sync(controller.queue, ^{});
    NSCAssert(updates == beforePIN + 1 && lastUpdate.state == 3 && [nativeVisibleName isEqual:@"Phone · 6514"], @"first Waiting renders PIN from selected node");
    emulateNativeWaitSuppression = NO;
    [AQTransfers removeObjectForKey:@"pin-test"];
    state.transferID = @"cancel-test";
    AQTransfers[state.transferID] = state;
    NSUInteger beforeCancelUpdate = updates;
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": state.transferID, @"state": @"cancelled"});
    dispatch_sync(controller.queue, ^{});
    NSCAssert(updates == beforeCancelUpdate && !state.transferID && !AQTransfers[@"cancel-test"], @"cancel cleanup without overwriting native UI");

    AQAirDropController *sender = [AQAirDropController new];
    AQOutgoingState *outgoing = [AQOutgoingState new];
    outgoing.controller = sender; outgoing.active = YES;
    outgoing.nodes = [NSMutableDictionary dictionary]; outgoing.deviceIDs = [NSMutableDictionary dictionary];
    sender.aq_outgoingState = outgoing;
    NSUInteger beforeUnknownOriginal = originalControllerSends;
    AQSend(sender, NULL, nil, NSUUID.UUID, nil, nil);
    NSCAssert(originalControllerSends == beforeUnknownOriginal + 1 && !outgoing.transferID, @"unowned target goes to native");
    AQAirDropNode *selected = [SFAirDropNode new];
    selected.nodeIdentifier = NSUUID.UUID; selected.realName = @"Phone";
    outgoing.nodes[@"device"] = selected; outgoing.deviceIDs[selected.nodeIdentifier] = @"device";
    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    NSString *sentID = outgoing.transferID;
    AQTransferToken *sentToken = objc_getAssociatedObject(selected, &AQNodeTransferKey);
    NSCAssert(sentID && [sentToken.identifier isEqual:sentID] && outgoing.token == sentToken, @"send tags selected node with transfer token");
    drainMain();
    NSCAssert(AQTransfers[sentID] == outgoing && sends == 1 && originalControllerSends == beforeUnknownOriginal + 1, @"known QS target sends without original fallback");
    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    dispatch_sync(sender.queue, ^{});
    NSCAssert(lastUpdate.state == 10, @"busy rejection uses failed state");
    originalCancelNode = AQTestCancelNode;
    AQCancelNode(nil, NULL, selected);
    AQCancelNode(nil, NULL, selected);
    AQCancelNode(nil, NULL, [SFAirDropNode new]);
    drainMain();
    NSCAssert(originalNodeCancels == 3 && cancels == 1 && [cancelledID isEqual:sentID], @"original always runs; only tagged transfer cancelled once");
    AQTransferToken *staleToken = [[AQTransferToken alloc] initWithIdentifier:sentID];
    outgoing.token = staleToken;
    objc_setAssociatedObject(selected, &AQNodeTransferKey, staleToken, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    AQCancelNode(nil, NULL, selected);
    outgoing.transferID = @"new-transfer";
    drainMain();
    NSCAssert(originalNodeCancels == 4 && cancels == 1, @"queued stale ID does not cancel a newer transfer");
    objc_setAssociatedObject(selected, &AQNodeTransferKey, [[AQTransferToken alloc] initWithIdentifier:@"unknown"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    AQCancelNode(nil, NULL, selected);
    drainMain();
    NSCAssert(originalNodeCancels == 5 && cancels == 1, @"unregistered ID is ignored");
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": sentID, @"state": @"cancelled"});
    NSCAssert([outgoing.transferID isEqual:@"new-transfer"] && !AQTransfers[sentID], @"stale terminal event preserves newer transfer");
    outgoing.transferID = sentID;
    outgoing.token = [[AQTransferToken alloc] initWithIdentifier:sentID];
    AQTransfers[sentID] = outgoing;
    AQCancel(sender, NULL);
    outgoing.transferID = @"new-transfer";
    drainMain();
    NSCAssert(cancels == 1, @"stale controller cancellation preserves newer transfer");

    originalInvalidate = AQTestInvalidate;
    AQDevices = @[@{ @"id": @"device", @"name": @"Phone" }];
    outgoing.transferID = nil; outgoing.token = nil; outgoing.active = YES;
    NSUInteger beforeSend = sends, beforeCancel = cancels;
    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    NSString *pendingID = outgoing.transferID;
    AQCancelNode(nil, NULL, selected);
    drainMain();
    NSCAssert(sends == beforeSend && cancels == beforeCancel && !AQTransfers[pendingID] && !outgoing.transferID, @"pre-registration node cancellation prevents send");

    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    pendingID = outgoing.transferID;
    NSUInteger originalCancelsBefore = originalControllerCancels;
    AQCancel(sender, NULL);
    drainMain();
    NSCAssert(originalControllerCancels == originalCancelsBefore + 1 && sends == beforeSend + 1 && cancels == beforeCancel && [outgoing.transferID isEqual:pendingID], @"targetless native cancellation does not cancel QS");
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": pendingID, @"state": @"cancelled"});
    dispatch_sync(sender.queue, ^{});
    beforeSend = sends;

    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    NSString *inflightID = outgoing.transferID;
    drainMain();
    NSCAssert(sends == beforeSend + 1, @"registered transfer started");
    AQCancelNode(nil, NULL, selected);
    AQInvalidate(sender, NULL);
    drainMain();
    NSCAssert(cancels == beforeCancel + 1 && [cancelledID isEqual:inflightID], @"invalidation does not discard queued cancellation");

    outgoing.active = YES; outgoing.transferID = nil; outgoing.token = nil;
    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    NSString *oldID = outgoing.transferID;
    drainMain();
    AQCancelNode(nil, NULL, selected);
    outgoing.transferID = nil; outgoing.token = nil;
    AQSend(sender, NULL, @[[NSURL URLWithString:@"https://example.org"]], selected, nil, nil);
    NSString *newID = outgoing.transferID;
    drainMain();
    NSCAssert(cancels == beforeCancel + 1 && AQTransfers[newID] == outgoing, @"old token cannot cancel new transfer");
    AQHandleTransferEvent(@{@"direction": @"outgoing", @"id": oldID, @"state": @"cancelled"});
    NSCAssert([outgoing.transferID isEqual:newID] && AQTransfers[newID] == outgoing, @"old event cannot clear new transfer");
    invalidations = 0;
    AQAirDropController *early = [AQAirDropController new];
    AQActivate(early, NULL, nil);
    AQInvalidate(early, NULL);
    AQInvalidate(early, NULL);
    drainMain();
    NSCAssert(starts == 0 && stops == 0 && invalidations == 2, @"invalidated before acquisition releases no discovery user");
    AQAirDropController *first = [AQAirDropController new], *second = [AQAirDropController new];
    AQActivate(first, NULL, nil); AQActivate(second, NULL, nil);
    drainMain();
    NSCAssert(starts == 1 && stops == 0 && originalActivations == 3, @"native activation and controller group acquire");
    AQInvalidate(first, NULL); AQInvalidate(first, NULL);
    drainMain();
    NSCAssert(stops == 0 && invalidations == 4, @"duplicate invalidation preserves the other controller");
    AQInvalidate(second, NULL); AQInvalidate(second, NULL);
    drainMain();
    NSCAssert(stops == 1 && invalidations == 6, @"last controller releases exactly once");
    AQAirDropController *failedController = [AQAirDropController new];
    AQOutgoingState *failedState = [AQOutgoingState new];
    failedState.controller = failedController; failedState.active = YES;
    failedState.nodes = [NSMutableDictionary dictionary]; failedState.deviceIDs = [NSMutableDictionary dictionary];
    AQFixtureCreateFailure = YES;
    NSUInteger ownedBefore = AQOwnedUUIDs.count;
    AQPublishDevices(failedState, @[@{@"id": @"failure", @"name": @"Phone"}]); dispatch_sync(failedController.queue, ^{});
    NSCAssert(failedController.availableNodes.count == 0 && failedState.nodes.count == 0 && failedState.deviceIDs.count == 0 && AQOwnedUUIDs.count == ownedBefore, @"failed backing reaches neither controller nodes nor UUID routing/reservations");
    AQFixtureCreateFailure = NO;
    NSLog(@"AQOutgoing tests passed");
} }
