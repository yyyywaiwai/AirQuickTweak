#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <objc/runtime.h>
#import <math.h>
#import "AQHookSignature.h"
#import "AQModernDiscovery.h"
#import "AQNativeNode.h"

@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
- (void)startDiscovery;
- (void)stopDiscovery;
- (void)sendToDevice:(NSString *)device urls:(NSArray<NSURL *> *)urls identifier:(NSString *)identifier;
@end

@interface AQNearbyBridge (AQOutgoingCancellation)
- (BOOL)cancelOutgoingTransfer:(NSString *)identifier;
@end

@interface AQBrowserNode : NSObject
@property(nonatomic, strong) NSUUID *nodeIdentifier;
@property(nonatomic, strong) NSUUID *endpointUUID;
@property(nonatomic, copy) NSString *displayName;
@property(nonatomic, copy) NSString *realName;
@property(nonatomic, copy) NSString *secondaryName;
@property(nonatomic, copy) NSString *model;
@property(nonatomic, copy) NSString *transportBundleID;
@property(nonatomic, getter=isUnknown) BOOL unknown;
@property(nonatomic, readonly) BOOL isMe;
@property(nonatomic, readonly) BOOL isKnown;
@end

@protocol AQBrowserDelegate <NSObject>
@optional
- (void)browserWillChangePeople:(id)browser;
- (void)browser:(id)browser didDeletePersonAtIndex:(NSUInteger)index;
- (void)browser:(id)browser didInsertPersonAtIndex:(NSUInteger)index;
- (void)browserDidChangePeople:(id)browser;
- (void)browserDidUpdatePeople:(id)browser;
- (void)browserDidUpdateMePeople:(NSArray *)me knownPeople:(NSArray *)known unknownPeople:(NSArray *)unknown;
@end

@interface AQBrowser : NSObject
@property(nonatomic, readonly) NSArray *people;
@property(nonatomic, readonly) NSMutableDictionary *nodeIDToNode;
@property(nonatomic, weak) id<AQBrowserDelegate> delegate;
@property(nonatomic, weak) id<AQBrowserDelegate> batchDelegate;
@property(nonatomic, weak) id<AQBrowserDelegate> diffableDelegate;
@end

@interface NSProgress (AQAirDropProgress)
- (instancetype)sf_initWithAppBundle:(NSString *)bundle sessionID:(NSString *)session andPersonRealName:(NSString *)name;
- (void)setSf_transferState:(long long)state;
- (void)setSf_initiator:(unsigned int)initiator;
- (void)_publish;
- (void)_unpublish;
@end

@interface AQNodeState : NSObject
@property(nonatomic, copy) NSString *deviceID;
@property(nonatomic, copy) NSString *transferID;
@property(nonatomic) BOOL available;
@property(nonatomic) BOOL cancelRequested;
@property(nonatomic, strong) NSProgress *progress;
@property(nonatomic, copy) NSString *progressName;
@property(nonatomic, copy) NSString *progressBundle;
@property(nonatomic, copy) NSString *progressSession;
@property(nonatomic, weak) AQBrowser *browser;
@end
@implementation AQNodeState
@end

@interface AQBrowserState : NSObject
@property(nonatomic, weak) AQBrowser *browser;
@property(nonatomic) BOOL active;
@property(nonatomic, strong) NSMutableDictionary<NSString *, AQBrowserNode *> *nodes;
@end
@implementation AQBrowserState
@end

@interface AQBrowser (AQState)
@property(nonatomic, strong) AQBrowserState *aq_browserState;
@end

// Coexistence checks inspect native nodes as well as our synthetic nodes.
static char AQNodeStateKey;
static NSMutableSet<NSUUID *> *AQBrowserOwnedIDs;
static NSHashTable<AQBrowserState *> *AQBrowsers;
static NSMutableDictionary<NSString *, AQBrowserNode *> *AQBrowserTransfers;
static NSArray<NSDictionary *> *AQBrowserDevices;

FOUNDATION_EXPORT BOOL AQBrowserOwnsUUID(NSUUID *uuid) {
    @synchronized (AQBrowserState.class) { return uuid && [AQBrowserOwnedIDs containsObject:uuid]; }
}
static NSUUID *AQBrowserNewUUID(AQBrowser *browser) {
    @synchronized (AQBrowserState.class) {
        if (!AQBrowserOwnedIDs) AQBrowserOwnedIDs = [NSMutableSet set];
        if (AQBrowserOwnedIDs.count >= 2048) return nil;
        for (NSUInteger attempt = 0; attempt < 4; attempt++) {
            NSUUID *uuid = NSUUID.UUID;
            if (!browser.nodeIDToNode[uuid] && ![AQBrowserOwnedIDs containsObject:uuid]) { [AQBrowserOwnedIDs addObject:uuid]; return uuid; }
        }
        return nil;
    }
}

static void AQOnMain(dispatch_block_t block);

// All browser state and Nearby bridge calls are serialized on the main queue.
static void AQReleaseProgress(AQNodeState *state) {
    NSProgress *progress = state.progress;
    if (!progress) return;
    state.progress = nil;
    state.progressName = nil;
    state.progressBundle = nil;
    state.progressSession = nil;
    progress.cancellationHandler = nil;
    [progress _unpublish];
}

static void AQCancelNodeTransfer(AQNodeState *state) {
    if (!state.transferID || state.cancelRequested) return;
    state.cancelRequested = YES;
    [AQNearbyBridge.shared cancelOutgoingTransfer:state.transferID];
}

static BOOL AQProgressNameUnique(AQBrowserNode *node, NSArray *people) {
    if (![node.realName isKindOfClass:NSString.class] || !node.realName.length) return NO;
    for (AQBrowserNode *other in people) {
        if (other != node && [other.realName isEqualToString:node.realName]) return NO;
    }
    return YES;
}

static void AQPublishProgress(AQBrowserNode *node, AQNodeState *state, id bundleID, id sessionID) {
    AQReleaseProgress(state);
    if (![bundleID isKindOfClass:NSString.class] || ![bundleID length] ||
        ![sessionID isKindOfClass:NSString.class] || ![sessionID length] ||
        !AQProgressNameUnique(node, state.browser.people)) return;
    for (AQBrowserNode *other in AQBrowserTransfers.allValues) {
        AQNodeState *otherState = objc_getAssociatedObject(other, &AQNodeStateKey);
        if (otherState != state && otherState.progress && [otherState.progressName isEqualToString:node.realName] &&
            [otherState.progressBundle isEqualToString:bundleID] && [otherState.progressSession isEqualToString:sessionID]) return;
    }
    Class cls = NSProgress.class;
    const char *objects[] = {"@", "@", "@"};
    const char *stateArg[] = { @encode(long long) };
    const char *initiatorArg[] = { @encode(unsigned int) };
    if (!AQMethodMatchesSignature(cls, @selector(sf_initWithAppBundle:sessionID:andPersonRealName:), "@", objects, 3) ||
        !AQMethodMatches(cls, @selector(setSf_transferState:), stateArg, 1) ||
        !AQMethodMatches(cls, @selector(setSf_initiator:), initiatorArg, 1) ||
        !AQMethodMatches(cls, @selector(_publish), NULL, 0) || !AQMethodMatches(cls, @selector(_unpublish), NULL, 0)) return;
    NSProgress *progress = [[cls alloc] sf_initWithAppBundle:bundleID sessionID:sessionID andPersonRealName:node.realName];
    if (![progress isKindOfClass:NSProgress.class]) return;
    progress.totalUnitCount = 10000;
    progress.completedUnitCount = 0;
    [progress setSf_initiator:1];
    [progress setSf_transferState:0];
    __weak AQNodeState *weakState = state;
    NSString *identifier = [state.transferID copy];
    progress.cancellationHandler = ^{
        AQOnMain(^{
            AQNodeState *current = weakState;
            if ([current.transferID isEqual:identifier]) AQCancelNodeTransfer(current);
        });
    };
    state.progress = progress;
    state.progressName = node.realName;
    state.progressBundle = bundleID;
    state.progressSession = sessionID;
    [progress _publish];
}

static void AQUpdateBrowser(AQBrowser *browser) {
    AQBrowserState *state = browser.aq_browserState;
    if (!state.active) return;
    NSArray *old = [browser.people copy] ?: @[];
    NSMutableArray *people = [NSMutableArray array];
    for (AQBrowserNode *node in old) if (!objc_getAssociatedObject(node, &AQNodeStateKey)) [people addObject:node];
    NSMutableSet *present = [NSMutableSet set];
    for (NSDictionary *device in AQBrowserDevices ?: @[]) {
        if (![device isKindOfClass:NSDictionary.class]) continue;
        NSString *deviceID = device[@"id"], *name = device[@"name"];
        if (![deviceID isKindOfClass:NSString.class] || !deviceID.length || ![name isKindOfClass:NSString.class] || [present containsObject:deviceID]) continue;
        AQBrowserNode *node = state.nodes[deviceID];
        AQNodeState *existingState = objc_getAssociatedObject(node, &AQNodeStateKey);
        if (node && !existingState.available) {
            if (existingState.transferID) continue;
            [state.nodes removeObjectForKey:deviceID];
            node = nil;
        }
        if (!node) {
            NSUUID *uuid = AQBrowserNewUUID(browser);
            if (!uuid) continue;
            node = AQCreateNativeNode(NSClassFromString(@"SFAirDropNode"), uuid);
            if (!node) {
                @synchronized (AQBrowserState.class) { [AQBrowserOwnedIDs removeObject:uuid]; }
                continue;
            }
            node.nodeIdentifier = uuid;
            if ([node respondsToSelector:@selector(setEndpointUUID:)]) node.endpointUUID = uuid;
            node.transportBundleID = @"com.apple.UIKit.activity.AirDrop";
            node.unknown = YES;
            AQNodeState *nodeState = [AQNodeState new];
            nodeState.deviceID = deviceID;
            nodeState.available = YES;
            nodeState.browser = browser;
            objc_setAssociatedObject(node, &AQNodeStateKey, nodeState, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            state.nodes[deviceID] = node;
        }
        ((AQNodeState *)objc_getAssociatedObject(node, &AQNodeStateKey)).available = YES;
        node.realName = name;
        node.displayName = name;
        node.model = @"Android";
        [present addObject:deviceID];
        [people addObject:node];
    }
    for (NSString *deviceID in state.nodes.allKeys) {
        if ([present containsObject:deviceID]) continue;
        AQBrowserNode *node = state.nodes[deviceID];
        AQNodeState *nodeState = objc_getAssociatedObject(node, &AQNodeStateKey);
        nodeState.available = NO;
        if (nodeState.transferID) [people addObject:node];
        else [state.nodes removeObjectForKey:deviceID];
    }
    for (AQBrowserNode *node in people) {
        AQNodeState *nodeState = objc_getAssociatedObject(node, &AQNodeStateKey);
        if (nodeState.progress && (![nodeState.progressName isEqualToString:node.realName] || !AQProgressNameUnique(node, people)))
            AQReleaseProgress(nodeState);
    }
    NSMutableSet<NSUUID *> *nativeIDs = [NSMutableSet set];
    for (AQBrowserNode *node in people) if (!objc_getAssociatedObject(node, &AQNodeStateKey) && node.nodeIdentifier) [nativeIDs addObject:node.nodeIdentifier];
    NSIndexSet *collisions = [people indexesOfObjectsPassingTest:^BOOL(AQBrowserNode *node, NSUInteger index, BOOL *stop) {
        return objc_getAssociatedObject(node, &AQNodeStateKey) && [nativeIDs containsObject:node.nodeIdentifier];
    }];
    [people removeObjectsAtIndexes:collisions];
    id<AQBrowserDelegate> delegate = browser.delegate;
    if ([delegate respondsToSelector:@selector(browserWillChangePeople:)]) [delegate browserWillChangePeople:browser];
    for (NSUUID *uuid in [browser.nodeIDToNode.allKeys copy]) {
        id node = browser.nodeIDToNode[uuid];
        if (objc_getAssociatedObject(node, &AQNodeStateKey)) [browser.nodeIDToNode removeObjectForKey:uuid];
    }
    for (AQBrowserNode *node in people) {
        if (!node.nodeIdentifier) continue;
        id existing = browser.nodeIDToNode[node.nodeIdentifier];
        if (!existing || existing == node || !objc_getAssociatedObject(node, &AQNodeStateKey)) browser.nodeIDToNode[node.nodeIdentifier] = node;
    }
    // Native getChangedIndexesForClientPeopleList reads this ivar directly.
    [browser setValue:[people copy] forKey:@"people"];
    for (NSUInteger i = old.count; i > 0; i--)
        if ([people indexOfObject:old[i - 1]] != i - 1 && [delegate respondsToSelector:@selector(browser:didDeletePersonAtIndex:)]) [delegate browser:browser didDeletePersonAtIndex:i - 1];
    for (NSUInteger i = 0; i < people.count; i++)
        if ([old indexOfObject:people[i]] != i && [delegate respondsToSelector:@selector(browser:didInsertPersonAtIndex:)]) [delegate browser:browser didInsertPersonAtIndex:i];
    if ([delegate respondsToSelector:@selector(browserDidChangePeople:)]) [delegate browserDidChangePeople:browser];
    id<AQBrowserDelegate> diffable = browser.diffableDelegate;
    if ([diffable respondsToSelector:@selector(browserDidUpdateMePeople:knownPeople:unknownPeople:)]) {
        NSMutableArray *me = [NSMutableArray array], *known = [NSMutableArray array], *unknown = [NSMutableArray array];
        for (AQBrowserNode *node in people) {
            if ([node respondsToSelector:@selector(isMe)] && node.isMe) [me addObject:node];
            else if ([node respondsToSelector:@selector(isKnown)] && node.isKnown) [known addObject:node];
            else [unknown addObject:node];
        }
        [diffable browserDidUpdateMePeople:me knownPeople:known unknownPeople:unknown];
    }
    id<AQBrowserDelegate> batch = browser.batchDelegate;
    if ([batch respondsToSelector:@selector(browserDidUpdatePeople:)]) [batch browserDidUpdatePeople:browser];
}

static void AQOnMain(dispatch_block_t block) {
    if (NSThread.isMainThread) block();
    else dispatch_async(dispatch_get_main_queue(), block);
}

static NSArray<NSURL *> *AQValidatedURLs(id items) {
    if (![items isKindOfClass:NSArray.class] || [items count] == 0) return nil;
    for (id item in items) {
        if (![item isKindOfClass:NSURL.class]) return nil;
        NSURL *url = item;
        if (url.isFileURL) {
            NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:nil];
            BOOL regular = [attributes[NSFileType] isEqual:NSFileTypeRegular];
            BOOL folder = [attributes[NSFileType] isEqual:NSFileTypeDirectory] && url.hasDirectoryPath;
            if ((!regular && !folder) || ![NSFileManager.defaultManager isReadableFileAtPath:url.path]) return nil;
        } else if ([items count] > 1 || !url.scheme.length) return nil;
    }
    return [items copy];
}

static BOOL AQHandleNodeSend(AQBrowserNode *node, id bundleID, id sessionID, id items) {
    AQNodeState *state = objc_getAssociatedObject(node, &AQNodeStateKey);
    if (AQModernLookupUUID(node.nodeIdentifier, NULL)) return YES;
    if (!state) return AQBrowserOwnsUUID(node.nodeIdentifier);
    id snapshot = [items isKindOfClass:NSArray.class] ? [items copy] : nil;
    id bundle = [bundleID isKindOfClass:NSString.class] ? [bundleID copy] : nil;
    id session = [sessionID isKindOfClass:NSString.class] ? [sessionID copy] : nil;
    AQOnMain(^{
        AQBrowserState *browserState = state.browser.aq_browserState;
        if (!browserState.active || !state.available || browserState.nodes[state.deviceID] != node || state.transferID) return;
        for (AQBrowserNode *other in state.browser.people) {
            if (!objc_getAssociatedObject(other, &AQNodeStateKey) && [other.nodeIdentifier isEqual:node.nodeIdentifier]) return;
        }
        NSArray<NSURL *> *urls = AQValidatedURLs(snapshot);
        if (!urls) {
            node.secondaryName = @"送信できない項目です";
            AQUpdateBrowser(state.browser);
            return;
        }
        NSString *identifier = NSUUID.UUID.UUIDString;
        state.transferID = identifier;
        state.cancelRequested = NO;
        if (!AQBrowserTransfers) AQBrowserTransfers = [NSMutableDictionary dictionary];
        AQBrowserTransfers[identifier] = node;
        [AQNearbyBridge.shared sendToDevice:state.deviceID urls:urls identifier:identifier];
        AQPublishProgress(node, state, bundle, session);
    });
    return YES;
}

%group AQBrowserLifecycle
%hook AQBrowser
%property(nonatomic, strong) AQBrowserState *aq_browserState;
- (void)start {
    AQBrowser *browser = self;
    if (&%orig) {
        %orig;
    }
    AQBrowserState *state;
    @synchronized (browser) {
        state = browser.aq_browserState;
        if (!state) {
            state = [AQBrowserState new];
            state.browser = browser;
            state.nodes = [NSMutableDictionary dictionary];
            browser.aq_browserState = state;
        }
    }
    AQOnMain(^{
        AQBrowser *browser = state.browser;
        if (!browser || state.active) return;
        state.active = YES;
        if (!AQBrowsers) AQBrowsers = [NSHashTable weakObjectsHashTable];
        BOOL first = AQBrowsers.allObjects.count == 0;
        [AQBrowsers addObject:state];
        if (first) [AQNearbyBridge.shared startDiscovery];
        AQUpdateBrowser(browser);
    });
}
- (void)stop {
    AQBrowser *browser = self;
    if (&%orig) {
        %orig;
    }
    AQBrowserState *state = browser.aq_browserState;
    AQOnMain(^{
        if (!state.active) return;
        state.active = NO;
        for (AQBrowserNode *node in state.nodes.allValues) AQReleaseProgress(objc_getAssociatedObject(node, &AQNodeStateKey));
        [AQBrowsers removeObject:state];
        if (AQBrowsers.allObjects.count == 0) { [AQNearbyBridge.shared stopDiscovery]; AQBrowserDevices = nil; }
    });
}
%end
%end

static void AQInstallBrowserLifecycle(Class browser) {
    %init(AQBrowserLifecycle, AQBrowser = browser);
}

%group AQBrowserUpdate
%hook AQBrowser
- (void)updateDiscoveredPeople {
    AQBrowser *browser = self;
    %orig;
    AQOnMain(^{ AQUpdateBrowser(browser); });
}
%end
%end

%group AQBrowserNodeSend6
%hook AQBrowserNode
- (void)startSendForBundleID:(id)bundleID sessionID:(id)sessionID items:(id)items description:(id)description previewImage:(CGImageRef)preview fromShareSheet:(BOOL)shareSheet {
    AQBrowserNode *node = self;
    if (!AQHandleNodeSend(node, bundleID, sessionID, items)) %orig;
}
static BOOL AQInstallNodeSend6(Class node) {
    %init(AQBrowserNodeSend6, AQBrowserNode = node);
    return &%orig != NULL;
}
%end
%end

%group AQBrowserNodeSend5
%hook AQBrowserNode
- (void)startSendForBundleID:(id)bundleID sessionID:(id)sessionID items:(id)items description:(id)description previewImage:(CGImageRef)preview {
    AQBrowserNode *node = self;
    if (!AQHandleNodeSend(node, bundleID, sessionID, items)) %orig;
}
static BOOL AQInstallNodeSend5(Class node) {
    %init(AQBrowserNodeSend5, AQBrowserNode = node);
    return &%orig != NULL;
}
%end
%end

%group AQBrowserCancellation
%hook AQBrowserNode
- (void)cancelSend {
    AQBrowserNode *node = self;
    AQNodeState *state = objc_getAssociatedObject(node, &AQNodeStateKey);
    if (AQModernLookupUUID(node.nodeIdentifier, NULL)) return;
    if (!state) {
        if (!AQBrowserOwnsUUID(node.nodeIdentifier)) %orig;
        return;
    }
    AQOnMain(^{
        AQCancelNodeTransfer(state);
    });
}
%end
%end

static BOOL AQInstallNodeSendGate(Class node) {
    SEL selector = @selector(startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:);
    const char *arguments[] = {"@", "@", "@", "@", @encode(CGImageRef), @encode(BOOL)};
    BOOL installed;
    if (AQMethodMatches(node, selector, arguments, 6)) {
        installed = AQInstallNodeSend6(node);
    } else {
        selector = @selector(startSendForBundleID:sessionID:items:description:previewImage:);
        if (!AQMethodMatches(node, selector, arguments, 5)) return NO;
        installed = AQInstallNodeSend5(node);
    }
    NSLog(@"AirQuick: node send gate installed=%d", installed);
    return installed;
}

static void AQInstallBrowser(void) {
    @autoreleasepool {
        if (![NSProcessInfo.processInfo.processName isEqualToString:@"AirDrop"]) return;
        Class browser = NSClassFromString(@"SFAirDropBrowser"), node = NSClassFromString(@"SFAirDropNode");
        if (!AQInstallNodeSendGate(node)) { NSLog(@"AirQuick: node send gate preflight failed"); return; }
        if (!browser || !node || !class_getInstanceVariable(browser, "_people")) { NSLog(@"AirQuick: AirDrop browser classes unavailable"); return; }
        AQInstallBrowserLifecycle(browser);
        if (class_getInstanceMethod(browser, @selector(updateDiscoveredPeople))) {
            %init(AQBrowserUpdate, AQBrowser = browser);
        }
        %init(AQBrowserCancellation, AQBrowserNode = node);
        [[NSNotificationCenter defaultCenter] addObserverForName:@"AQDevicesChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSArray *devices = note.userInfo[@"devices"];
            if (![devices isKindOfClass:NSArray.class]) return;
            AQBrowserDevices = devices;
            for (AQBrowserState *state in AQBrowsers.allObjects) AQUpdateBrowser(state.browser);
        }];
        [[NSNotificationCenter defaultCenter] addObserverForName:@"AQTransferChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSDictionary *event = note.userInfo;
            if (![event[@"direction"] isEqual:@"outgoing"]) return;
            NSString *identifier = event[@"id"], *status = event[@"state"];
            if (![identifier isKindOfClass:NSString.class] || ![status isKindOfClass:NSString.class]) return;
            AQBrowserNode *node = AQBrowserTransfers[identifier];
            AQNodeState *state = objc_getAssociatedObject(node, &AQNodeStateKey);
            if (!state || ![state.transferID isEqual:identifier]) return;
            NSProgress *progress = state.progress;
            if (progress) {
                id amount = event[@"progress"];
                if ([status isEqual:@"sending"] && [amount isKindOfClass:NSNumber.class] && isfinite([amount doubleValue]))
                    progress.completedUnitCount = (int64_t)(fmax(0, fmin(1, [amount doubleValue])) * progress.totalUnitCount);
                if ([status isEqual:@"finished"]) progress.completedUnitCount = progress.totalUnitCount;
                long long sendState = [status isEqual:@"waiting"] ? 2 : [status isEqual:@"sending"] ? 3 :
                    [status isEqual:@"finished"] ? 6 : [status isEqual:@"cancelled"] ? 4 : [status isEqual:@"failed"] ? 5 : -1;
                if (sendState >= 0) [progress setSf_transferState:sendState];
            }
            if ([status isEqual:@"waiting"] && [event[@"pin"] isKindOfClass:NSString.class]) node.secondaryName = [@"PIN: " stringByAppendingString:event[@"pin"]];
            else if ([status isEqual:@"connecting"]) node.secondaryName = @"接続中";
            else if ([status isEqual:@"sending"]) node.secondaryName = @"送信中";
            else if ([status isEqual:@"finished"]) node.secondaryName = @"送信済み";
            else if ([status isEqual:@"failed"]) node.secondaryName = @"送信失敗";
            else if ([status isEqual:@"cancelled"]) node.secondaryName = @"キャンセル済み";
            if ([status isEqual:@"finished"] || [status isEqual:@"failed"] || [status isEqual:@"cancelled"]) {
                [AQBrowserTransfers removeObjectForKey:identifier];
                if ([state.transferID isEqual:identifier]) state.transferID = nil;
                if (progress) dispatch_async(dispatch_get_main_queue(), ^{ if (state.progress == progress) AQReleaseProgress(state); });
            }
            AQUpdateBrowser(state.browser);
        }];
    }
}

%ctor { AQInstallBrowser(); }
