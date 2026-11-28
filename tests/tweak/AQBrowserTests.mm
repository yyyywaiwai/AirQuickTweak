#import "AQBrowser.inc"
#import "AQNativeNodeFixture.h"

// Exercise the Logos-generated implementations and original-call slots.
#define AQBrowserStart _logos_method$AQBrowserLifecycle$AQBrowser$start
#define AQBrowserStop _logos_method$AQBrowserLifecycle$AQBrowser$stop
#define AQBrowserUpdateDiscoveredPeople _logos_method$AQBrowserUpdate$AQBrowser$updateDiscoveredPeople
#define AQNodeSend _logos_method$AQBrowserNodeSend6$AQBrowserNode$startSendForBundleID$sessionID$items$description$previewImage$fromShareSheet$
#define AQOriginalNodeSend _logos_orig$AQBrowserNodeSend6$AQBrowserNode$startSendForBundleID$sessionID$items$description$previewImage$fromShareSheet$
#define AQNodeSend5 _logos_method$AQBrowserNodeSend5$AQBrowserNode$startSendForBundleID$sessionID$items$description$previewImage$
#define AQOriginalNodeSend5 _logos_orig$AQBrowserNodeSend5$AQBrowserNode$startSendForBundleID$sessionID$items$description$previewImage$
#define AQNodeCancel _logos_method$AQBrowserCancellation$AQBrowserNode$cancelSend

@interface AQBrowserNode ()
@property(nonatomic, strong) id node;
@end

static NSUUID *modernOwnedUUID;
BOOL AQModernLookupUUID(NSUUID *uuid, NSString **device) { if (device) *device = nil; return uuid && [uuid isEqual:modernOwnedUUID]; }
static NSUInteger installedNodeHooks;
static BOOL missingNodeOriginal;
static SEL installedSendSelector;
static IMP installedSendReplacement;
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    installedNodeHooks++;
    if (selector == @selector(startSendForBundleID:sessionID:items:description:previewImage:) ||
        selector == @selector(startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:)) {
        installedSendSelector = selector;
        installedSendReplacement = replacement;
    }
    if (original) *original = missingNodeOriginal ? NULL : method_getImplementation(class_getInstanceMethod(cls, selector));
}
static NSUInteger originalNodeSends;
static SEL originalSendSelector;
static NSArray *originalSendArguments;
static CGImageRef originalSendPreview;
static BOOL originalSendShareSheet;
static void AQRecordOriginalSend(SEL selector, id a, id b, id c, id d, CGImageRef preview, BOOL shareSheet) {
    originalNodeSends++;
    originalSendSelector = selector;
    originalSendArguments = @[a ?: NSNull.null, b ?: NSNull.null, c ?: NSNull.null, d ?: NSNull.null];
    originalSendPreview = preview;
    originalSendShareSheet = shareSheet;
}
@interface AQNodeGateFixture : NSObject @end
@implementation AQNodeGateFixture
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(CGImageRef)e fromShareSheet:(BOOL)f { AQRecordOriginalSend(_cmd, a, b, c, d, e, f); }
@end
@interface AQBadNodeGateFixture : NSObject @end
@implementation AQBadNodeGateFixture
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(id)e fromShareSheet:(BOOL)f {}
@end
@interface AQNodeGateFixture5 : NSObject @end
@implementation AQNodeGateFixture5
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(CGImageRef)e { AQRecordOriginalSend(_cmd, a, b, c, d, e, NO); }
@end
@interface AQBadNodeGateFixture5 : NSObject @end
@implementation AQBadNodeGateFixture5
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(id)e {}
@end
@interface AQBadSixGoodFiveFixture : AQNodeGateFixture5 @end
@implementation AQBadSixGoodFiveFixture
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(id)e fromShareSheet:(BOOL)f {}
@end

static NSUInteger starts, stops, sends;
static void AQTestOriginalNodeSend(id, SEL, id, id, id, id, CGImageRef, BOOL) { originalNodeSends++; }
static NSString *lastDevice;
@implementation AQNearbyBridge
+ (instancetype)shared { static AQNearbyBridge *b; static dispatch_once_t once; dispatch_once(&once, ^{ b = [AQNearbyBridge new]; }); return b; }
- (void)startDiscovery { starts++; }
- (void)stopDiscovery { stops++; }
- (void)sendToDevice:(NSString *)device urls:(NSArray<NSURL *> *)urls identifier:(NSString *)identifier { sends++; lastDevice = device; }
- (void)cancelTransfer:(NSString *)identifier {}
@end

@implementation AQBrowserNode
- (CGImageRef)displayIcon { return AQFixtureDisplayIcon(self); }
- (void)setDisplayIcon:(CGImageRef)image { AQFixtureSetDisplayIcon(self, image); }
#if !AQ_TEST_NODE_ENDPOINT_UUID
@dynamic endpointUUID;
#endif
- (NSUInteger)hash { return AQFixtureNativeHash(self.node); }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:AQBrowserNode.class] && self.node == [other node]; }
@end
@interface SFAirDropNode : AQBrowserNode @end
@implementation SFAirDropNode @end
@implementation AQBrowser
- (instancetype)init { if ((self = [super init])) _nodeIDToNode = [NSMutableDictionary dictionary]; return self; }
- (void)dealloc { AQBrowserStop(self, NULL); }
@end
@interface SFAirDropBrowser : AQBrowser @end
@implementation SFAirDropBrowser
- (void)start {}
- (void)stop {}
@end

@interface AQTestDelegate : NSObject <AQBrowserDelegate>
@property NSUInteger updates;
@property NSUInteger insertions;
@property NSUInteger deletions;
@property NSUInteger diffable;
@end
@implementation AQTestDelegate
- (void)browserDidUpdatePeople:(id)browser { self.updates++; }
- (void)browser:(id)browser didInsertPersonAtIndex:(NSUInteger)index { self.insertions++; }
- (void)browser:(id)browser didDeletePersonAtIndex:(NSUInteger)index { self.deletions++; }
- (void)browserDidUpdateMePeople:(NSArray *)me knownPeople:(NSArray *)known unknownPeople:(NSArray *)unknown { self.diffable++; }
@end

static void AQTestInstalledSend(BOOL five, AQBrowserNode *node, SEL selector, NSArray *items, CGImageRef preview) {
    if (five) AQNodeSend5(node, selector, @"bundle", @"session", items, @"description", preview);
    else AQNodeSend(node, selector, @"bundle", @"session", items, @"description", preview, YES);
}

static void AQTestBrowserConstructor(BOOL five) {
    SEL selector = five ? @selector(startSendForBundleID:sessionID:items:description:previewImage:) :
                          @selector(startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:);
    Method method = class_getInstanceMethod(five ? AQNodeGateFixture5.class : AQNodeGateFixture.class, selector);
    NSCAssert(class_addMethod(SFAirDropNode.class, selector, method_getImplementation(method), method_getTypeEncoding(method)), @"install the observed OS selector");
    NSString *processName = NSProcessInfo.processInfo.processName;
    NSProcessInfo.processInfo.processName = @"AirDrop";
    installedSendReplacement = NULL;
    AQInstallBrowser();
    NSProcessInfo.processInfo.processName = processName;
    NSCAssert(installedSendSelector == selector && installedSendReplacement == (five ? (IMP)AQNodeSend5 : (IMP)AQNodeSend), @"both build modes select five when alone and prefer six when both exist");

    NSArray *items = @[[NSURL URLWithString:@"https://example.org"]];
    CGImageRef preview = (CGImageRef)(uintptr_t)1;
    NSUInteger nativeBefore = originalNodeSends, sendsBefore = sends;
    AQBrowserNode *apple = [SFAirDropNode new]; apple.nodeIdentifier = NSUUID.UUID; apple.node = @"native-apple";
    AQTestInstalledSend(five, apple, selector, items, preview);
    NSArray *expectedArguments = @[@"bundle", @"session", items, @"description"];
    NSCAssert(originalNodeSends == nativeBefore + 1 && originalSendSelector == selector &&
              [originalSendArguments isEqual:expectedArguments] && originalSendPreview == preview && originalSendShareSheet == !five,
              @"Apple forwards every argument and selector through the exact original ABI");
    AQBrowser *browser = [SFAirDropBrowser new];
    AQBrowserStart(browser, @selector(start));
    AQBrowserDevices = @[@{@"id": @"abi-peer", @"name": @"Android"}]; AQUpdateBrowser(browser);
    AQBrowserNode *android = browser.people.lastObject;
    NSCAssert(android && browser.people.count == 1, @"constructor ABI fixture publishes a QS node");
    AQTestInstalledSend(five, android, selector, items, preview);
    NSCAssert(sends == sendsBefore + 1 && originalNodeSends == nativeBefore + 1, @"each ABI sends QS through the bridge only");
    AQNodeState *state = objc_getAssociatedObject(android, &AQNodeStateKey);
    state.transferID = nil;
    AQBrowserDevices = @[]; AQUpdateBrowser(browser);
    AQTestInstalledSend(five, android, selector, items, preview);
    AQBrowserNode *copied = [SFAirDropNode new]; copied.nodeIdentifier = android.nodeIdentifier;
    AQTestInstalledSend(five, copied, selector, items, preview);
    NSCAssert(sends == sendsBefore + 1 && originalNodeSends == nativeBefore + 1, @"each ABI blocks associated and copied stale QS UUIDs");
    modernOwnedUUID = apple.nodeIdentifier;
    AQTestInstalledSend(five, apple, selector, items, preview);
    modernOwnedUUID = nil;
    NSCAssert(originalNodeSends == nativeBefore + 1, @"each ABI blocks modern-owned UUIDs");
    AQBrowserStop(browser, @selector(stop));
}

static void AQTestNativeBrowserNoop(id, SEL) {}
static void AQTestPrepareBrowserHooks(void) {
    AQInstallBrowserLifecycle(AQBrowser.class);
    installedNodeHooks = 0;
    _logos_orig$AQBrowserLifecycle$AQBrowser$start = NULL;
    _logos_orig$AQBrowserLifecycle$AQBrowser$stop = NULL;
    _logos_orig$AQBrowserUpdate$AQBrowser$updateDiscoveredPeople = AQTestNativeBrowserNoop;
    _logos_orig$AQBrowserCancellation$AQBrowserNode$cancelSend = AQTestNativeBrowserNoop;
}

int main() { @autoreleasepool {
    AQTestPrepareBrowserHooks();
    AQBrowser *propertyProbe = [AQBrowser new];
    propertyProbe.aq_browserState = [AQBrowserState new];
    NSCAssert(propertyProbe.aq_browserState && ![AQBrowser new].aq_browserState, @"Logos stores retained per-browser state");
    NSCAssert(!AQInstallNodeSendGate(Nil) && !AQInstallNodeSendGate(AQBadNodeGateFixture.class) && !AQInstallNodeSendGate(AQBadNodeGateFixture5.class) && installedNodeHooks == 0, @"missing and incompatible 5/6 selectors are not hooked");
    AQOriginalNodeSend = NULL;
    NSCAssert(AQInstallNodeSendGate(AQNodeGateFixture.class) && installedNodeHooks == 1 && AQOriginalNodeSend, @"node gate installs without browser class");
    Class observedNode = objc_allocateClassPair(NSObject.class, "AQObservedNodeEncoding", 0);
    SEL sendSelector = @selector(startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:);
    IMP fixtureIMP = method_getImplementation(class_getInstanceMethod(AQNodeGateFixture.class, sendSelector));
    NSCAssert(observedNode && class_addMethod(observedNode, sendSelector, fixtureIMP, "v60@0:8@16@24@32@40^{CGImage=}48B56"), @"observed iOS 17 signature fixture");
    objc_registerClassPair(observedNode); AQOriginalNodeSend = NULL;
    NSCAssert(AQInstallNodeSendGate(observedNode) && installedNodeHooks == 2, @"observed iOS 17 encoding is accepted");
    AQOriginalNodeSend5 = NULL;
    NSCAssert(AQInstallNodeSendGate(AQNodeGateFixture5.class) && AQOriginalNodeSend5 && installedSendReplacement == (IMP)AQNodeSend5, @"five-argument selector has its own wrapper and original");
    NSCAssert(AQInstallNodeSendGate(AQBadSixGoodFiveFixture.class) && installedSendReplacement == (IMP)AQNodeSend5, @"incompatible six-argument selector falls back to compatible five-argument selector");
    Class observedNode5 = objc_allocateClassPair(NSObject.class, "AQObservedNodeEncoding15", 0);
    SEL sendSelector5 = @selector(startSendForBundleID:sessionID:items:description:previewImage:);
    IMP fixtureIMP5 = method_getImplementation(class_getInstanceMethod(AQNodeGateFixture5.class, sendSelector5));
    NSCAssert(observedNode5 && class_addMethod(observedNode5, sendSelector5, fixtureIMP5, "v56@0:8@16@24@32@40^{CGImage=}48"), @"observed iOS 15 signature fixture");
    objc_registerClassPair(observedNode5);
    NSCAssert(AQInstallNodeSendGate(observedNode5) && installedSendReplacement == (IMP)AQNodeSend5, @"observed iOS 15 encoding is accepted");
    missingNodeOriginal = YES;
    NSCAssert(!AQInstallNodeSendGate(AQNodeGateFixture.class) && !AQInstallNodeSendGate(AQNodeGateFixture5.class), @"missing originals keep both node gates closed");
    missingNodeOriginal = NO;
    AQOriginalNodeSend = AQTestOriginalNodeSend;
    AQBrowserNode *unknownNode = [SFAirDropNode new];
    AQNodeSend(unknownNode, NULL, nil, nil, nil, nil, NULL, NO);
    NSCAssert(originalNodeSends == 1, @"unowned native node passes through");
    NSURL *url = [NSURL URLWithString:@"https://example.org"];
    NSURL *file = [NSURL fileURLWithPath:@"/etc/hosts"];
    NSCAssert(!AQValidatedURLs(nil) && !AQValidatedURLs(@[]) && !AQValidatedURLs(@[@"text"]), @"invalid input");
    NSCAssert(AQValidatedURLs(@[url]).count == 1 && AQValidatedURLs(@[file]).count == 1, @"valid URLs");
    NSCAssert(!AQValidatedURLs(@[url, file]) && !AQValidatedURLs(@[[NSURL URLWithString:@"relative"]]), @"non-file URLs");
    NSCAssert(!AQValidatedURLs(@[[NSURL fileURLWithPath:@"/no-such-airquick-file"]]) && !AQValidatedURLs(@[[NSURL fileURLWithPath:@"/tmp"]]), @"unreadable or directory");
    AQTestDelegate *delegate = [AQTestDelegate new];
    AQBrowser *a = [AQBrowser new], *b = [AQBrowser new];
    a.delegate = delegate; a.batchDelegate = delegate; a.diffableDelegate = delegate;
    AQBrowserStart(a, NULL); AQBrowserStart(a, NULL); AQBrowserStart(b, NULL);
    NSCAssert(starts == 1 && stops == 0, @"shared discovery starts once");
    AQBrowserDevices = (id)@[@{ @"id": @"one", @"name": @"Phone" }, @{ @"id": @"one", @"name": @"duplicate" }, @"invalid"];
    AQUpdateBrowser(a);
    NSCAssert(a.people.count == 1 && a.nodeIDToNode.count == 1 && delegate.insertions == 1 && delegate.diffable > 0, @"node and delegates");
    AQBrowserNode *node = a.people.firstObject;
    NSCAssert([node respondsToSelector:@selector(setEndpointUUID:)] == (BOOL)AQ_TEST_NODE_ENDPOINT_UUID, @"fixture covers the real presence or absence of the optional setter");
#if AQ_TEST_NODE_ENDPOINT_UUID
    NSCAssert([node.endpointUUID isEqual:node.nodeIdentifier], @"available endpoint UUID receives the same identity");
#endif
    NSCAssert([node.transportBundleID isEqual:@"com.apple.UIKit.activity.AirDrop"], @"native AirDrop image identifier");
    NSCAssert(AQFixtureDisplayIcon(node) && CGImageGetWidth(AQFixtureDisplayIcon(node)) == 180, @"legacy browser publishes a renderable icon");
    AQUpdateBrowser(a);
    NSCAssert(a.people.firstObject == node && delegate.deletions == 0, @"stable identity");
    id backing = node.node;
    NSUUID *identity = node.nodeIdentifier;
    NSUInteger hash = node.hash;
    AQBrowserDevices = @[@{@"id": @"one", @"name": @"Phone"}, @{@"id": @"two", @"name": @"Phone"}];
    AQUpdateBrowser(a);
    AQBrowserNode *second = a.people.lastObject;
    NSMutableSet *selected = [NSMutableSet setWithArray:a.people];
    NSCAssert(selected.count == 2 && ![node isEqual:second] && ![second isEqual:node] &&
              ![identity isEqual:second.nodeIdentifier], @"same-name peers have distinct backing identities in the native selection set");
    AQBrowserDevices = @[@{@"id": @"two", @"name": @"Phone"}, @{@"id": @"one", @"name": @"Renamed"}];
    AQUpdateBrowser(a);
    NSCAssert(a.people.lastObject == node && node.node == backing && node.nodeIdentifier == identity && node.hash == hash &&
              [node.displayName isEqual:@"Renamed"] && [selected containsObject:node], @"rename and reorder preserve the selected backing and hash");
    AQBrowserDevices = @[@{@"id": @"one", @"name": @"Phone"}]; AQUpdateBrowser(a);
    NSCAssert(a.people.count == 1 && a.people.firstObject == node && [selected containsObject:second], @"peer loss keeps surviving identity and selected-node lifetime");
    AQNodeSend(node, NULL, nil, nil, @[url], nil, NULL, NO);
    NSCAssert(sends == 1 && [lastDevice isEqual:@"one"], @"send correct device");
    AQNodeSend(node, NULL, nil, nil, @[url], nil, NULL, NO);
    NSCAssert(sends == 1, @"one transfer per node");
    AQBrowserDevices = @[];
    AQUpdateBrowser(a);
    NSCAssert(a.people.count == 1 && a.people.firstObject == node, @"in-flight node survives discovery removal");
    AQBrowserDevices = @[@{ @"id": @"one", @"name": @"Phone" }];
    AQUpdateBrowser(a);
    NSCAssert(a.people.count == 1 && a.people.firstObject == node, @"rediscovery retains identity");
    AQNodeState *nodeState = objc_getAssociatedObject(node, &AQNodeStateKey);
    NSCAssert(!nodeState.available, @"reappearance cannot reactivate in-flight identity");
    nodeState.transferID = nil;
    AQUpdateBrowser(a);
    NSCAssert(a.people.count == 1 && a.people.firstObject != node, @"post-terminal reappearance has fresh identity");
    AQBrowserDevices = @[];
    AQUpdateBrowser(a);
    NSCAssert(a.people.count == 0 && a.nodeIDToNode.count == 0, @"terminal node removed when no longer discovered");
    AQBrowserNode *apple = [SFAirDropNode new]; apple.nodeIdentifier = NSUUID.UUID; apple.node = @"native-apple";
    [a setValue:@[apple] forKey:@"people"]; a.nodeIDToNode[apple.nodeIdentifier] = apple;
    AQBrowserDevices = @[@{@"id": @"coexist", @"name": @"Android"}]; AQUpdateBrowser(a);
    NSCAssert(a.people.count == 2 && a.people.firstObject == apple && a.nodeIDToNode[apple.nodeIdentifier] == apple, @"native and synthetic browser people coexist");
    AQBrowserNode *android = a.people.lastObject;
    AQBrowserDevices = @[@{@"id": @"coexist", @"name": @"Android"}, @{@"id": @"second", @"name": @"Second"}]; AQUpdateBrowser(a);
    NSUInteger beforeDeletes = delegate.deletions, beforeInserts = delegate.insertions;
    AQBrowserDevices = @[@{@"id": @"second", @"name": @"Second"}, @{@"id": @"coexist", @"name": @"Android"}]; AQUpdateBrowser(a);
    NSCAssert(delegate.deletions == beforeDeletes + 2 && delegate.insertions == beforeInserts + 2, @"synthetic reorder emits indexed delete and insert");
    AQNodeSend(apple, NULL, nil, nil, nil, nil, NULL, NO);
    NSCAssert(originalNodeSends == 2, @"native browser send uses original");
    AQBrowserDevices = @[]; AQUpdateBrowser(a);
    NSCAssert(a.people.count == 1 && a.people.firstObject == apple, @"synthetic disappearance preserves native peer");
    NSUInteger originalBefore = originalNodeSends;
    AQNodeSend(android, NULL, nil, nil, @[url], nil, NULL, NO);
    NSCAssert(originalNodeSends == originalBefore, @"stale synthetic node never uses native");
    AQBrowserNode *copiedStale = [SFAirDropNode new]; copiedStale.nodeIdentifier = android.nodeIdentifier;
    AQNodeSend(copiedStale, NULL, nil, nil, @[url], nil, NULL, NO);
    NSCAssert(originalNodeSends == originalBefore, @"copied stale UUID is never routed to native");
    AQBrowserNode *crossOwned = [SFAirDropNode new]; crossOwned.nodeIdentifier = NSUUID.UUID; modernOwnedUUID = crossOwned.nodeIdentifier;
    AQNodeSend(crossOwned, NULL, nil, nil, @[url], nil, NULL, NO);
    NSCAssert(originalNodeSends == originalBefore, @"modern-owned UUID never falls through legacy node route");
    modernOwnedUUID = nil;
    AQBrowserDevices = @[@{@"id": @"coexist", @"name": @"Android"}]; AQUpdateBrowser(a);
    NSCAssert(a.people.count == 2 && a.people.lastObject != android, @"new appearance has a fresh node");
    AQBrowserStop(a, NULL); AQBrowserStop(a, NULL);
    NSCAssert(stops == 0, @"another browser retains discovery");
    AQBrowserStop(b, NULL);
    NSCAssert(stops == 1, @"discovery stopped once");
    AQNodeSend(node, NULL, nil, nil, @[url], nil, NULL, NO);
    NSCAssert(sends == 1, @"stopped browser cannot start transfer");
    @autoreleasepool { AQBrowser *temporary = [AQBrowser new]; AQBrowserStart(temporary, NULL); }
    NSCAssert(starts == 2 && stops == 2, @"dealloc stop does not retain browser");
    AQBrowser *failedBrowser = [AQBrowser new];
    AQBrowserDevices = @[@{@"id": @"failure", @"name": @"Phone"}]; AQFixtureCreateFailure = YES;
    NSUInteger ownedBefore = AQBrowserOwnedIDs.count;
    AQBrowserStart(failedBrowser, NULL);
    NSCAssert(failedBrowser.people.count == 0 && failedBrowser.nodeIDToNode.count == 0 && AQBrowserOwnedIDs.count == ownedBefore, @"failed native backing reaches neither UI nor reserved identities");
    AQFixtureCreateFailure = NO; AQUpdateBrowser(failedBrowser);
    NSCAssert(failedBrowser.people.count == 1 && [NSSet setWithArray:failedBrowser.people].count == 1, @"a later valid backing may be published safely");
    AQBrowserStop(failedBrowser, NULL);
    AQTestBrowserConstructor(YES);
    AQTestBrowserConstructor(NO);
    NSLog(@"AQBrowser tests passed");
} }
