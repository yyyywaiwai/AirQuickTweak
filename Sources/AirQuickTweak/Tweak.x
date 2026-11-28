#import <Foundation/Foundation.h>
#import <math.h>
@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
- (void)startDiscovery;
- (void)stopDiscovery;
- (void)sendToDevice:(NSString *)device urls:(NSArray<NSURL *> *)urls identifier:(NSString *)identifier;
- (void)cancelTransfer:(NSString *)identifier;
@end
#import <objc/runtime.h>
#import "AQHookSignature.h"
#import "AQNativeNode.h"

@interface AQAirDropNode : NSObject
@property(nonatomic, strong) NSUUID *nodeIdentifier;
@property(nonatomic, strong) NSUUID *endpointUUID;
@property(nonatomic, copy) NSString *displayName;
@property(nonatomic, copy) NSString *realName;
@property(nonatomic, copy) NSString *model;
@property(nonatomic, copy) NSString *transportBundleID;
@end

@interface AQAirDropUpdate : NSObject
- (instancetype)initWithSessionID:(NSString *)sessionID realName:(NSString *)realName;
@property(nonatomic) NSInteger state;
@property(nonatomic) double progress;
@end

@interface AQAirDropController : NSObject
@property(nonatomic, readonly) NSString *sessionID;
@property(nonatomic, readonly) dispatch_queue_t queue;
@property(nonatomic, copy) NSArray *availableNodes;
@property(nonatomic, readonly) id availableNodesChangedHandler;
@property(nonatomic, readonly) id transferUpdateChangedHandler;
@end

@interface AQTransferToken : NSObject
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property(nonatomic, copy, readonly) NSString *identifier;
@property(atomic) BOOL cancelled;
@end
@implementation AQTransferToken
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if ((self = [super init])) _identifier = [identifier copy];
    return self;
}
@end

@interface AQOutgoingState : NSObject
@property(nonatomic, weak) AQAirDropController *controller;
@property(atomic) BOOL active;
@property(nonatomic, strong) NSMutableDictionary<NSString *, AQAirDropNode *> *nodes;
@property(nonatomic, strong) NSMutableDictionary<NSUUID *, NSString *> *deviceIDs;
@property(nonatomic, copy) NSArray *nativeNodes;
@property(nonatomic, copy) NSArray *syntheticNodes;
@property(nonatomic, strong) NSMutableSet<NSString *> *retiredDevices;
@property(atomic, copy) NSString *transferID;
@property(atomic, strong) AQTransferToken *token;
@property(atomic, copy) NSString *transferName;
@property(atomic, copy) NSString *transferDevice;
@property(atomic, copy) NSString *pin;
@end
@implementation AQOutgoingState
@end

@interface AQAirDropController (AQState)
@property(nonatomic, strong) AQOutgoingState *aq_outgoingState;
@end

// Ownership probes also inspect foreign nodes that do not have tweak-added selectors.
static char AQNodeTransferKey, AQNodeOwnedKey;
static NSMutableSet<NSUUID *> *AQOwnedUUIDs;
static NSMutableSet<AQOutgoingState *> *AQControllers;
static NSMutableDictionary<NSString *, AQOutgoingState *> *AQTransfers;
static NSArray<NSDictionary *> *AQDevices;
static void (*originalSetAvailableNodes)(id, SEL, NSArray *);
static void AQHandleTransferEvent(NSDictionary *event);

#import "AQBlock.h"

static BOOL AQOwnedUUID(NSUUID *uuid) {
    @synchronized (AQOutgoingState.class) { return uuid && [AQOwnedUUIDs containsObject:uuid]; }
}
static NSUUID *AQNewOwnedUUID(NSArray *nativeNodes) {
    @synchronized (AQOutgoingState.class) {
        if (!AQOwnedUUIDs) AQOwnedUUIDs = [NSMutableSet set];
        if (AQOwnedUUIDs.count >= 2048) return nil;
        for (NSUInteger i = 0; i < 4; i++) {
            NSUUID *uuid = NSUUID.UUID;
            BOOL collision = [AQOwnedUUIDs containsObject:uuid];
            for (id node in nativeNodes) if ([node respondsToSelector:@selector(nodeIdentifier)] && [[node nodeIdentifier] isEqual:uuid]) collision = YES;
            if (!collision) { [AQOwnedUUIDs addObject:uuid]; return uuid; }
        }
        return nil;
    }
}
static NSArray *AQCombinedNodes(AQOutgoingState *state) {
    NSMutableArray *nodes = [NSMutableArray arrayWithArray:state.nativeNodes ?: @[]];
    for (AQAirDropNode *node in state.syntheticNodes ?: @[]) {
        BOOL collision = NO;
        for (id native in state.nativeNodes ?: @[]) if ([native respondsToSelector:@selector(nodeIdentifier)] && [[native nodeIdentifier] isEqual:node.nodeIdentifier]) { collision = YES; break; }
        if (!collision) [nodes addObject:node];
    }
    return nodes;
}

static void AQPublishDevices(AQOutgoingState *state, NSArray<NSDictionary *> *devices) {
    AQAirDropController *controller = state.controller;
    if (!controller || !state.active || !controller.queue) return;
    dispatch_async(controller.queue, ^{
        if (!state.active) return;
        Class nodeClass = NSClassFromString(@"SFAirDropNode");
        if (!nodeClass) return;
        NSMutableArray *nodes = [NSMutableArray array];
        if (!state.retiredDevices) state.retiredDevices = [NSMutableSet set];
        for (NSString *retired in [state.retiredDevices copy]) {
            if (state.transferID && [retired isEqual:state.transferDevice]) continue;
            [state.nodes removeObjectForKey:retired];
            [state.retiredDevices removeObject:retired];
        }
        NSMutableSet *present = [NSMutableSet set];
        [state.deviceIDs removeAllObjects];
        for (NSDictionary *device in devices) {
            NSString *deviceID = device[@"id"], *name = device[@"name"];
            if (![deviceID isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class] || [state.retiredDevices containsObject:deviceID]) continue;
            AQAirDropNode *node = state.nodes[deviceID];
            if (!node) {
                NSUUID *uuid = AQNewOwnedUUID(state.nativeNodes);
                if (!uuid) continue;
                node = AQCreateNativeNode(nodeClass, uuid);
                if (!node) {
                    @synchronized (AQOutgoingState.class) { [AQOwnedUUIDs removeObject:uuid]; }
                    continue;
                }
                objc_setAssociatedObject(node, &AQNodeOwnedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                node.nodeIdentifier = uuid;
                if ([node respondsToSelector:@selector(setEndpointUUID:)]) node.endpointUUID = uuid;
                node.transportBundleID = @"com.apple.UIKit.activity.AirDrop";
                state.nodes[deviceID] = node;
            }
            node.realName = name;
            node.displayName = state.pin && [deviceID isEqual:state.transferDevice] ? [NSString stringWithFormat:@"%@ · %@", name, state.pin] : name;
            node.model = @"Android";
            if (!node.nodeIdentifier) continue;
            state.deviceIDs[node.nodeIdentifier] = deviceID;
            [present addObject:deviceID];
            [nodes addObject:node];
        }
        NSString *transferDevice = state.transferID ? state.transferDevice : nil;
        AQAirDropNode *transferNode = transferDevice ? state.nodes[transferDevice] : nil;
        if (transferNode && ![present containsObject:transferDevice]) {
            [state.retiredDevices addObject:transferDevice];
            transferNode.displayName = state.pin ? [NSString stringWithFormat:@"%@ · %@", transferNode.realName, state.pin] : transferNode.realName;
            [present addObject:transferDevice];
            [nodes addObject:transferNode];
        }
        for (NSString *deviceID in state.nodes.allKeys) if (![present containsObject:deviceID]) [state.nodes removeObjectForKey:deviceID];
        state.syntheticNodes = nodes;
        NSArray *combined = AQCombinedNodes(state);
        if (originalSetAvailableNodes) originalSetAvailableNodes(controller, @selector(setAvailableNodes:), combined);
        else controller.availableNodes = combined;
        if (!AQInvokeHandler(controller.availableNodesChangedHandler, combined)) NSLog(@"AirQuick: available-nodes handler signature unavailable");
    });
}

static void AQPostUpdate(AQOutgoingState *state, NSInteger value, double progress) {
    AQAirDropController *controller = state.controller;
    if (!controller || !state.active || !controller.queue || !state.transferName) return;
    NSString *name = state.transferName;
    dispatch_async(controller.queue, ^{
        if (!state.active) return;
        Class updateClass = NSClassFromString(@"SDShareSheetAirDropTransferUpdate");
        if (!updateClass) return;
        AQAirDropUpdate *update = [[updateClass alloc] initWithSessionID:controller.sessionID realName:name];
        update.state = value;
        // The native share sheet divides this percentage by 100 before rendering.
        update.progress = isfinite(progress) ? fmax(0, fmin(1, progress)) * 100 : 0;
        if (!AQInvokeHandler(controller.transferUpdateChangedHandler, update)) NSLog(@"AirQuick: transfer handler signature unavailable");
    });
}

static BOOL AQMarkCancelled(AQTransferToken *token) {
    if (!token) return NO;
    @synchronized (token) {
        if (token.cancelled) return NO;
        token.cancelled = YES;
        return YES;
    }
}

static void AQDispatchCancel(AQTransferToken *token) {
    dispatch_async(dispatch_get_main_queue(), ^{
        AQOutgoingState *state = AQTransfers[token.identifier];
        if (state && state.token == token && [state.transferID isEqual:token.identifier])
            [AQNearbyBridge.shared cancelTransfer:token.identifier];
    });
}

static void AQHandleTransferEvent(NSDictionary *event) {
    if (![event[@"direction"] isEqual:@"outgoing"]) return;
    NSString *identifier = event[@"id"], *status = event[@"state"];
    if (![identifier isKindOfClass:NSString.class] || ![status isKindOfClass:NSString.class]) return;
    AQOutgoingState *state = AQTransfers[identifier];
    if (![status isEqual:@"sending"]) NSLog(@"AirQuick: outgoing event state=%@ tracked=%d active=%d", status, state != nil, state.active);
    if (!state) return;
    if (![state.transferID isEqual:identifier]) { [AQTransfers removeObjectForKey:identifier]; return; }
    if ([status isEqual:@"waiting"] && [event[@"pin"] isKindOfClass:NSString.class]) {
        state.pin = event[@"pin"];
        AQPublishDevices(state, AQDevices ?: @[]);
    }
    // Native suppresses consecutive Waiting updates, so reserve the first one for the PIN.
    NSInteger value = [status isEqual:@"finished"] ? 9 : [status isEqual:@"failed"] ? 10 : [status isEqual:@"sending"] ? 7 : ([status isEqual:@"waiting"] && state.pin.length) ? 3 : 0;
    // The native share-sheet re-tap handles cancelled UI itself; other cancellation sources remain unverified.
    if (value) AQPostUpdate(state, value, [event[@"progress"] doubleValue]);
    if ([status isEqual:@"finished"] || [status isEqual:@"failed"] || [status isEqual:@"cancelled"]) {
        [AQTransfers removeObjectForKey:identifier];
        @synchronized (state) {
            if ([state.transferID isEqual:identifier]) { state.transferID = nil; state.transferDevice = nil; state.pin = nil; state.token = nil; }
        }
        AQPublishDevices(state, AQDevices ?: @[]);
    }
}

%group AQControllerState
%hook AQAirDropController
%property(nonatomic, strong) AQOutgoingState *aq_outgoingState;
%end
%end

static void AQInstallControllerState(Class controller) {
    %init(AQControllerState, AQAirDropController = controller);
}

%group AQControllerNodes
%hook AQAirDropController
- (void)setAvailableNodes:(NSArray *)nodes {
    AQAirDropController *controller = self;
    AQOutgoingState *state = controller.aq_outgoingState;
    if (!state.active || (nodes && ![nodes isKindOfClass:NSArray.class])) {
        %orig;
        return;
    }
    NSMutableArray *native = [NSMutableArray array];
    for (id node in nodes) if (!objc_getAssociatedObject(node, &AQNodeOwnedKey)) [native addObject:node];
    state.nativeNodes = native;
    %orig(AQCombinedNodes(state));
    // Native may notify with its unmerged input after setting the property.
    if (controller.queue) dispatch_async(controller.queue, ^{
        if (state.active) AQInvokeHandler(controller.availableNodesChangedHandler, controller.availableNodes);
    });
}
// Publishing must bypass the merge hook, including the first device update.
static void AQInstallControllerNodeHooks(Class controller) {
    AQInstallControllerState(controller);
    %init(AQControllerNodes, AQAirDropController = controller);
    originalSetAvailableNodes = &%orig;
}

- (void)activateWithBundleID:(id)bundleID {
    AQAirDropController *controller = self;
    AQOutgoingState *state = controller.aq_outgoingState;
    if (state.active) {
        %orig;
        return;
    }
    state = [AQOutgoingState new];
    state.controller = controller;
    state.active = YES;
    state.nodes = [NSMutableDictionary dictionary];
    state.deviceIDs = [NSMutableDictionary dictionary];
    NSMutableArray *nativeNodes = [NSMutableArray array];
    for (id node in controller.availableNodes ?: @[]) if (!objc_getAssociatedObject(node, &AQNodeOwnedKey)) [nativeNodes addObject:node];
    state.nativeNodes = nativeNodes;
    controller.aq_outgoingState = state;
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!state.active) return;
        if (!AQControllers) AQControllers = [NSMutableSet set];
        if (!AQTransfers) AQTransfers = [NSMutableDictionary dictionary];
        BOOL first = AQControllers.count == 0;
        [AQControllers addObject:state];
        if (first) [AQNearbyBridge.shared startDiscovery];
        AQPublishDevices(state, AQDevices ?: @[]);
    });
}
- (void)invalidate {
    AQAirDropController *controller = self;
    AQOutgoingState *state = controller.aq_outgoingState;
    if (!state || !state.active) {
        %orig;
        return;
    }
    state.active = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![AQControllers containsObject:state]) return;
        [AQControllers removeObject:state];
        if (AQControllers.count == 0) { [AQNearbyBridge.shared stopDiscovery]; AQDevices = nil; }
    });
    %orig;
}
%end
%end

%group AQControllerSend
%hook AQAirDropController
- (void)send:(id)items to:(id)target itemPreviewData:(id)preview requestSource:(id)source {
    AQAirDropController *controller = self;
    AQOutgoingState *state = controller.aq_outgoingState;
    NSUUID *uuid = [target isKindOfClass:NSUUID.class] ? target : nil;
    if (!uuid && [target respondsToSelector:@selector(nodeIdentifier)]) uuid = [target nodeIdentifier];
    NSString *device = uuid ? state.deviceIDs[uuid] : nil;
    NSLog(@"AirQuick: outgoing selection active=%d known=%d busy=%d", state.active, device != nil, state.transferID != nil);
    BOOL owned = AQOwnedUUID(uuid) || (target && objc_getAssociatedObject(target, &AQNodeOwnedKey));
    if (owned && uuid) for (id native in state.nativeNodes ?: @[]) {
        if ([native respondsToSelector:@selector(nodeIdentifier)] && [[native nodeIdentifier] isEqual:uuid]) return;
    }
    if (!owned && !device) {
        %orig;
        return;
    }
    // A stale synthetic UUID remains owned after discovery and controller teardown.
    if (!state.active || !device) { NSLog(@"AirQuick: stale synthetic selection"); return; }
    if (state.transferID) {
        AQOutgoingState *rejected = [AQOutgoingState new];
        rejected.controller = controller;
        rejected.active = YES;
        rejected.transferName = state.nodes[device].realName;
        AQPostUpdate(rejected, 10, 0);
        return;
    }
    NSString *transferID = NSUUID.UUID.UUIDString;
    AQTransferToken *token = [[AQTransferToken alloc] initWithIdentifier:transferID];
    @synchronized (state) {
        state.token = token;
        state.transferID = transferID;
        state.transferName = state.nodes[device].realName;
        state.transferDevice = device;
    }
    AQAirDropNode *selectedNode = state.nodes[device];
    if (selectedNode) @synchronized (selectedNode) {
        objc_setAssociatedObject(selectedNode, &AQNodeTransferKey, token, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSMutableArray<NSURL *> *urls = [NSMutableArray array];
    BOOL valid = [items isKindOfClass:NSArray.class] && [items count] > 0;
    if (valid) for (id item in items) {
        if (![item isKindOfClass:NSURL.class]) { valid = NO; break; }
        NSURL *url = item;
        if (url.isFileURL && ![NSFileManager.defaultManager isReadableFileAtPath:url.path]) { valid = NO; break; }
        [urls addObject:url];
    }
    if (urls.count > 1) for (NSURL *url in urls) if (!url.isFileURL) valid = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (state.token != token || ![state.transferID isEqual:transferID]) return;
        if (!AQTransfers) AQTransfers = [NSMutableDictionary dictionary];
        AQTransfers[transferID] = state;
        if (token.cancelled || !state.active) {
            AQHandleTransferEvent(@{@"id": transferID, @"direction": @"outgoing", @"state": @"cancelled"});
            return;
        }
        if (!valid) {
            NSLog(@"AirQuick: unsupported or unreadable items");
            [[NSNotificationCenter defaultCenter] postNotificationName:@"AQTransferChanged" object:nil userInfo:@{@"id": transferID, @"direction": @"outgoing", @"state": @"failed"}];
            return;
        }
        [AQNearbyBridge.shared sendToDevice:device urls:urls identifier:transferID];
    });
}
static BOOL AQInstallControllerSendGate(Class controller) {
    SEL selector = @selector(send:to:itemPreviewData:requestSource:);
    const char *arguments[] = {"@", "@", "@", "@"};
    if (!AQMethodMatches(controller, selector, arguments, 4)) return NO;
    AQInstallControllerState(controller);
    %init(AQControllerSend, AQAirDropController = controller);
    BOOL installed = &%orig != NULL;
    NSLog(@"AirQuick: controller send gate installed=%d", installed);
    return installed;
}

%end
%end

@interface AQShareSheetSession : NSObject
- (void)cancelAirDropForNode:(id)node;
@end

%group AQSessionCancellation
%hook AQShareSheetSession
- (void)cancelAirDropForNode:(id)node {
    AQTransferToken *token;
    BOOL marked;
    @synchronized (node) {
        token = objc_getAssociatedObject(node, &AQNodeTransferKey);
        if (token) objc_setAssociatedObject(node, &AQNodeTransferKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        marked = AQMarkCancelled(token);
    }
    %orig;
    if (token) NSLog(@"AirQuick: outgoing native node cancel first=%d", marked);
    if (marked) AQDispatchCancel(token);
}
%end
%end

static void AQInstallOutgoing(void) {
    @autoreleasepool {
        Class controller = NSClassFromString(@"SDShareSheetAirDropController");
        Class node = NSClassFromString(@"SFAirDropNode");
        Class update = NSClassFromString(@"SDShareSheetAirDropTransferUpdate");
        Class session = NSClassFromString(@"SDShareSheetSession");
#if AQ_MODERN_INTEGRATION
        if (!AQInstallControllerSendGate(controller)) { NSLog(@"AirQuick: controller send gate preflight failed"); return; }
#endif
        if (!controller || !node || !update) { NSLog(@"AirQuick: native sharing classes unavailable"); return; }
        AQInstallControllerNodeHooks(controller);
#if !AQ_MODERN_INTEGRATION
        if (!AQInstallControllerSendGate(controller)) { NSLog(@"AirQuick: controller send gate preflight failed"); return; }
#endif
        if (session && class_getInstanceMethod(session, @selector(cancelAirDropForNode:))) {
            %init(AQSessionCancellation, AQShareSheetSession = session);
        }
        [[NSNotificationCenter defaultCenter] addObserverForName:@"AQDevicesChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSArray *devices = note.userInfo[@"devices"];
            if (![devices isKindOfClass:NSArray.class]) return;
            AQDevices = devices;
            for (AQOutgoingState *state in AQControllers) AQPublishDevices(state, devices);
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:@"AQTransferChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            AQHandleTransferEvent(note.userInfo);
        }];
    }
}

%ctor { AQInstallOutgoing(); }
