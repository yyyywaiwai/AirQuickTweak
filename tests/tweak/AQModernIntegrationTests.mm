#define AQ_MODERN_INTEGRATION 1
#import "AQModernIntegration.inc"

static NSMutableDictionary<NSUUID *, NSString *> *devices;
static NSMutableDictionary<NSString *, NSString *> *owners;
static NSMutableDictionary<NSString *, NSString *> *pins;
static NSMutableArray<NSNumber *> *states;
static NSUInteger requests, starts, cleanups, sends, cancellations, urlSends, textSends;
static BOOL requestAllowed = YES, decorationAllowed = YES, readyFlag;
static void (^requestCompletion)(id);
static void (^providerCompletion)(NSArray<NSURL *> *, NSString *, NSError *);
static NSArray<NSURL *> *lastURLs;
static NSString *lastText;
static NSString *lastID;
static BOOL gateAllowed = YES, discoveryAllowed = YES;
static NSUInteger gateInstalls, discoveryInstalls, lifecycleHooks;
static IMP installedAppear, installedDisappear;
static BOOL missingOriginal;
static NSUInteger nativeAppearCalls, nativeDisappearCalls;
static BOOL (^installedSubjectSelection)(NSUUID *);
static NSMutableDictionary<NSUUID *, NSString *> *portableStatuses;
static BOOL nativeDecorationAvailable;
static NSUUID *nativeDecorationUUID;
static id nativeDecorationController;
static double nativeDecorationProgress;
void AQModernClearDecorations(id controller) { (void)controller; }
void AQModernSetCancelHandler(void (*handler)(void *, void *)) { (void)handler; }
BOOL AQModernRenderDecoration(id controller, NSUUID *uuid, AQModernDecorationState state, double progress, NSString *failure, NSString *debug) {
    (void)failure; (void)debug;
    if (!nativeDecorationAvailable || !decorationAllowed) return NO;
    nativeDecorationController = controller; nativeDecorationUUID = uuid; nativeDecorationProgress = progress;
    [states addObject:@(state)];
    return YES;
}
BOOL AQInstallSubjectSelection(BOOL (^handler)(NSUUID *uuid)) { gateInstalls++; installedSubjectSelection = [handler copy]; return gateAllowed; }
BOOL AQModernDiscoverySetStatus(NSUUID *uuid, NSString *status) {
    if (!decorationAllowed) return NO;
    portableStatuses[uuid] = status;
    AQModernDecorationState state = [status isEqual:@"準備中"] ? AQModernDecorationPreparing : [status isEqual:@"確認待ち"] ? AQModernDecorationWaiting :
        [status hasPrefix:@"送信中"] ? AQModernDecorationSending : [status isEqual:@"送信済み"] ? AQModernDecorationSent :
        [status isEqual:@"キャンセル済み"] ? AQModernDecorationCancelled : AQModernDecorationFailed;
    [states addObject:@(state)]; return YES;
}

BOOL AQModernLookupUUID(NSUUID *uuid, NSString **device) { if (!devices[uuid]) return NO; if (device) *device = [devices[uuid] isEqual:@"<lost>"] ? nil : devices[uuid]; return YES; }
BOOL AQModernDiscoveryReserve(NSString *device, NSUUID *uuid, NSString *identifier) {
    if (![devices[uuid] isEqual:device] || owners[device]) return NO;
    owners[device] = identifier; return YES;
}
BOOL AQModernDiscoverySetPIN(NSString *device, NSString *identifier, NSString *pin) {
    if (![owners[device] isEqual:identifier]) return NO;
    if (pin) pins[device] = pin; else { [pins removeObjectForKey:device]; [owners removeObjectForKey:device]; }
    return YES;
}
void AQModernDiscoverySetSelectionReady(BOOL ready) { readyFlag = ready; }
BOOL AQModernInstallItemRequestObservation(Class navigation) { (void)navigation; return YES; }
void AQModernItemCacheBegin(id navigation) { (void)navigation; }
void AQModernItemCacheEnd(id navigation) { (void)navigation; }
BOOL AQInstallModernDiscovery(void) { discoveryInstalls++; return discoveryAllowed; }
BOOL AQModernRequestItemData(id controller, void (^completion)(id)) {
    (void)controller; requests++; if (!requestAllowed) return NO;
    requestCompletion = [completion copy]; return YES;
}
NSArray<NSItemProvider *> *AQModernProvidersFromItemData(id data) { return [data isKindOfClass:NSArray.class] ? data : nil; }
@interface AQModernProviderFiles ()
@property(nonatomic, copy) void (^mockCompletion)(NSArray<NSURL *> *, NSString *, NSError *);
@end
@implementation AQModernProviderFiles
- (instancetype)initWithProviders:(NSArray<NSItemProvider *> *)providers completion:(void (^)(NSArray<NSURL *> *, NSString *, NSError *))completion {
    NSCAssert(providers.count, @"providers required"); if ((self = [super init])) self.mockCompletion = completion; return self;
}
- (void)start { starts++; providerCompletion = [self.mockCompletion copy]; }
- (void)cancel { }
- (void)cleanup { cleanups++; self.mockCompletion = nil; }
@end
@implementation AQNearbyBridge
+ (instancetype)shared { static AQNearbyBridge *shared; static dispatch_once_t once; dispatch_once(&once, ^{ shared = [AQNearbyBridge new]; }); return shared; }
- (void)sendToDevice:(NSString *)device urls:(NSArray<NSURL *> *)urls identifier:(NSString *)identifier {
    NSCAssert(device.length && urls.count && identifier.length, @"send contract"); sends++; urlSends++; lastURLs = [urls copy]; lastID = identifier;
}
- (void)sendToDevice:(NSString *)device text:(NSString *)text identifier:(NSString *)identifier {
    NSCAssert(device.length && text.length && identifier.length, @"text send contract"); sends++; textSends++; lastText = [text copy]; lastID = identifier;
}
- (BOOL)cancelOutgoingTransfer:(NSString *)identifier { NSCAssert(identifier.length, @"cancel identifier"); cancellations++; return YES; }
@end
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    lifecycleHooks++;
    if (selector == @selector(viewDidAppear:)) installedAppear = replacement;
    if (selector == @selector(viewDidDisappear:)) installedDisappear = replacement;
    if (original) *original = missingOriginal ? NULL : method_getImplementation(class_getInstanceMethod(cls, selector));
}

@interface AQPreflightDiscovery : NSObject @end
@implementation AQPreflightDiscovery
- (void)viewDidAppear:(BOOL)animated { nativeAppearCalls++; }
- (void)viewDidDisappear:(BOOL)animated { nativeDisappearCalls++; }
@end
@interface AQPreflightNavigation : NSObject @end
@implementation AQPreflightNavigation
- (void)airDropViewServiceDidRequestDismissal {}
@end

@interface AQTestView : NSObject
@property(nonatomic, strong) id window;
@end
@implementation AQTestView @end
@interface AQTestController : NSObject
@property(nonatomic, strong) NSArray *childViewControllers;
@property(nonatomic, weak) id parentViewController;
@property(nonatomic, strong) id navigationController;
@property(nonatomic, strong) AQTestView *view;
@property(nonatomic) BOOL isBeingDismissed;
@property(nonatomic) BOOL isMovingFromParentViewController;
@end
@implementation AQTestController @end
@interface AQPortableNavigation : NSObject
@property(nonatomic, weak) id topViewController;
@end
@implementation AQPortableNavigation
- (void)airDropViewServiceRequestingSharedItemsWithDataRequest:(id)request completionHandler:(void (^)(id))completion {}
@end
static void appear(id controller) {
    ((void (*)(id, SEL, BOOL))installedAppear)(controller, @selector(viewDidAppear:), NO);
}
static void disappear(id controller) {
    ((void (*)(id, SEL, BOOL))installedDisappear)(controller, @selector(viewDidDisappear:), NO);
}
static void originalDismiss(id n, SEL s) { (void)n; (void)s; }
static void flush(double seconds) { [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]]; }
static AQTestController *makeController(Class pickerClass) {
    (void)pickerClass;
    AQTestController *controller = [AQTestController new];
    AQPortableNavigation *navigation = [AQPortableNavigation new];
    controller.navigationController = navigation; navigation.topViewController = controller;
    controller.childViewControllers = @[];
    controller.view = [AQTestView new]; controller.view.window = [NSObject new];
    AQModernSession *session = [AQModernSession new]; session.controller = controller; session.picker = controller;
    session.visible = YES; session.generation = 1; session.transfers = [NSMutableDictionary dictionary];
    [AQModernSessions setObject:session forKey:controller]; return controller;
}
static void satisfyRequest(void) { void (^completion)(id) = requestCompletion; NSCAssert(completion, @"request exists"); requestCompletion = nil; completion(@[[NSItemProvider new]]); }
static void satisfyProvider(void) { NSCAssert(providerCompletion, @"provider exists"); providerCompletion(@[[NSURL fileURLWithPath:@"/tmp/fixture"]], nil, nil); }
static void event(NSString *identifier, NSString *state, id extra) {
    NSMutableDictionary *d = [@{@"direction":@"outgoing", @"id":identifier, @"state":state} mutableCopy];
    if ([state isEqual:@"waiting"] && extra) d[@"pin"] = extra;
    if ([state isEqual:@"sending"] && extra) d[@"progress"] = extra;
    AQModernTransferEvent(d);
}
int main(void) { @autoreleasepool {
    NSCAssert(!AQInstallPortableUI() && lifecycleHooks == 0 && gateInstalls == 0, @"missing UIKit leaves process untouched");
    Class viewController = objc_allocateClassPair(AQPreflightDiscovery.class, "UIViewController", 0);
    NSCAssert(viewController, @"UIKit fixture class"); objc_registerClassPair(viewController);
    gateAllowed = NO; NSCAssert(!AQInstallPortableUI() && lifecycleHooks == 0, @"subject gate failure does not hook UIKit");
    gateAllowed = YES; discoveryAllowed = NO;
    NSCAssert(!AQInstallPortableUI() && lifecycleHooks == 0, @"discovery failure does not hook UIKit");
    discoveryAllowed = YES; missingOriginal = YES;
    NSCAssert(!AQInstallPortableUI() && !AQModernEnabled && lifecycleHooks == 2, @"missing original keeps lifecycle readiness disabled");
    appear([AQTestController new]); disappear([AQTestController new]);
    NSCAssert(nativeAppearCalls == 0 && nativeDisappearCalls == 0, @"missing original is never invoked");
    missingOriginal = NO;
    NSCAssert(AQInstallPortableUI() && AQModernEnabled && lifecycleHooks == 4, @"shared UUID route enables both lifecycle hooks");
    appear([AQTestController new]); disappear([AQTestController new]);
    NSCAssert(nativeAppearCalls == 1 && nativeDisappearCalls == 1, @"unrelated controller preserves each native lifecycle call");
    Class pickerClass = AQTestController.class;
    AQModernSessions = [NSMapTable weakToStrongObjectsMapTable]; AQModernTransfers = [NSMutableDictionary dictionary];
    AQModernEnabled = YES;
    devices = [NSMutableDictionary dictionary]; owners = [NSMutableDictionary dictionary]; pins = [NSMutableDictionary dictionary]; states = [NSMutableArray array];
    portableStatuses = [NSMutableDictionary dictionary];
    AQTestController *controller = makeController(pickerClass);
    NSCAssert(AQModernPicker(controller) == controller, @"stock top controller and item-request capability");
    AQPortableNavigation *navigation = controller.navigationController;
    NSObject *covered = [NSObject new]; navigation.topViewController = covered; NSCAssert(!AQModernPicker(controller), @"covered stock screen is not active");
    navigation.topViewController = controller;
    NSCAssert(!AQModernPicker(nil) && !AQModernPicker([NSObject new]), @"invalid controller");

    NSUUID *uuid = [NSUUID UUID]; devices[uuid] = @"one";
    AQModernSelect(uuid, @"one", controller);
    NSCAssert(requests == 1 && owners[@"one"] && states.lastObject.unsignedIntegerValue == AQModernDecorationPreparing, @"reserve and prepare before consent");
    NSString *identifier = [owners[@"one"] copy]; satisfyRequest(); NSCAssert(starts == 1, @"provider start");
    event(identifier, @"finished", nil);
    NSCAssert([owners[@"one"] isEqual:identifier] && cleanups == 0 && sends == 0 &&
              states.lastObject.unsignedIntegerValue == AQModernDecorationPreparing, @"pre-start terminal event ignored");
    satisfyProvider();
    NSCAssert(sends == 1 && [lastID isEqual:identifier], @"one send");
    NSCAssert(states.lastObject.unsignedIntegerValue == AQModernDecorationPreparing, @"provider completion is not recipient consent");
    event(identifier, @"waiting", @"1234"); NSCAssert([pins[@"one"] isEqual:@"1234"] && states.lastObject.unsignedIntegerValue == AQModernDecorationWaiting, @"waiting only after PIN");
    event(identifier, @"sending", @0.4); NSCAssert(states.lastObject.unsignedIntegerValue == AQModernDecorationSending, @"progress");
    event(identifier, @"finished", nil); NSCAssert(states.lastObject.unsignedIntegerValue == AQModernDecorationSent && [owners[@"one"] isEqual:identifier] && cleanups == 1, @"files clean immediately while Sent remains visible");
    event(identifier, @"finished", nil); NSCAssert(cleanups == 1, @"terminal once");
    flush(3.1);
    NSCAssert(!owners[@"one"] && !pins[@"one"], @"terminal metadata expires");

    // A later attempt must reuse the host's item data while creating a new loader.
    NSUInteger oldStarts = starts, oldRequests = requests;
    AQModernSelect(uuid, @"one", controller);
    NSCAssert(requests == oldRequests && starts == oldStarts + 1, @"retry uses cached providers and a fresh loader");
    void (^lateProvider)(NSArray *, NSString *, NSError *) = [providerCompletion copy]; satisfyProvider();
    NSCAssert(sends == 2, @"second transfer starts"); AQModernSelect(uuid, @"one", controller);
    NSCAssert(cancellations == 1 && !owners[@"one"], @"retap after send cancels once"); lateProvider(@[[NSURL fileURLWithPath:@"/tmp/late"]], nil, nil);
    NSCAssert(sends == 2 && cancellations == 1, @"late provider ignored");

    AQModernSelect(uuid, @"one", controller); NSString *first = [owners[@"one"] copy]; satisfyProvider(); event(first, @"waiting", @"7890");
    AQTestController *other = makeController(pickerClass); AQModernSelect(uuid, @"one", other);
    NSCAssert([owners[@"one"] isEqual:first] && [pins[@"one"] isEqual:@"7890"], @"busy session cannot clear other PIN");
    NSCAssert(states.lastObject.unsignedIntegerValue == AQModernDecorationFailed, @"busy shows failure");
    disappear(other); NSCAssert([owners[@"one"] isEqual:first] && [pins[@"one"] isEqual:@"7890"], @"other hide cannot release owner");
    disappear(controller); NSCAssert(!owners[@"one"] && !pins[@"one"], @"owner hide cleans own reservation");
    NSCAssert(![[AQModernSessions objectForKey:controller] providers], @"hide releases cache");

    // One pending host request is shared by multiple selections, including a re-tap.
    AQTestController *pending = makeController(pickerClass); NSUUID *uuid2 = [NSUUID UUID]; devices[uuid2] = @"two";
    oldRequests = requests; oldStarts = starts;
    AQModernSelect(uuid, @"one", pending); void (^lateRequest)(id) = [requestCompletion copy];
    AQModernSelect(uuid, @"one", pending);
    NSCAssert(!owners[@"one"], @"retap cancels pending transfer");
    AQModernSelect(uuid, @"one", pending); AQModernSelect(uuid2, @"two", pending);
    NSCAssert(requests == oldRequests + 1 && starts == oldStarts, @"concurrent waiters share one request");
    satisfyRequest(); NSCAssert(starts == oldStarts + 2, @"both live waiters start distinct loaders");
    disappear(pending);
    oldStarts = starts; lateRequest(@[[NSItemProvider new]]);
    NSCAssert(starts == oldStarts && ![[AQModernSessions objectForKey:pending] providers], @"late callback cannot revive hidden session");

    AQTestController *hidden = makeController(pickerClass);
    AQModernSelect(uuid, @"one", hidden); void (^hiddenRequest)(id) = [requestCompletion copy];
    disappear(hidden); oldStarts = starts;
    hiddenRequest(@[[NSItemProvider new]]);
    NSCAssert(starts == oldStarts && ![[AQModernSessions objectForKey:hidden] providers], @"first reply after hide ignored");

    AQTestController *failure = makeController(pickerClass); requestAllowed = NO;
    AQModernSelect(uuid, @"one", failure);
    NSCAssert(!owners[@"one"] && ![[AQModernSessions objectForKey:failure] requestPending], @"immediate request failure resets state");
    requestAllowed = YES; oldRequests = requests;
    AQModernSelect(uuid, @"one", failure);
    NSCAssert(requests == oldRequests + 1 && owners[@"one"], @"immediate failure allows retry");
    disappear(failure);

    // An expired response cannot fulfil a later request in the same generation.
    AQTestController *timeout = makeController(pickerClass); oldRequests = requests;
    AQModernSelect(uuid, @"one", timeout); void (^expiredRequest)(id) = [requestCompletion copy];
    flush(15.2); NSCAssert(!owners[@"one"], @"request deadline cancels waiter");
    AQModernSelect(uuid, @"one", timeout); NSCAssert(requests == oldRequests + 2, @"retry after deadline requests again");
    oldStarts = starts; expiredRequest(@[[NSItemProvider new]]);
    NSCAssert(starts == oldStarts && ![[AQModernSessions objectForKey:timeout] providers], @"expired callback ignored");
    satisfyRequest(); NSCAssert(starts == oldStarts + 1, @"new request completes");
    disappear(timeout);

    // Text and files are mutually exclusive payloads and retries reuse the same provider request.
    AQTestController *payload = makeController(pickerClass); oldRequests = requests;
    NSUInteger priorSends = sends, priorURLs = urlSends, priorTexts = textSends;
    AQModernSelect(uuid, @"one", payload); satisfyRequest();
    NSString *sample = @"日本語と emoji 🐈\nplain text";
    void (^beforeStart)(NSArray *, NSString *, NSError *) = [providerCompletion copy];
    AQModernSelect(uuid, @"one", payload);
    beforeStart(nil, sample, nil); beforeStart(@[[NSURL fileURLWithPath:@"/tmp/late"]], nil, nil);
    NSCAssert(sends == priorSends && !owners[@"one"], @"late text and file callbacks ignored before send");
    AQModernSelect(uuid, @"one", payload);
    NSCAssert(requests == oldRequests + 1, @"cancelled pre-start retry uses cache");
    void (^lateText)(NSArray *, NSString *, NSError *) = [providerCompletion copy];
    providerCompletion(nil, sample, nil);
    NSCAssert(sends == priorSends + 1 && textSends == priorTexts + 1 && urlSends == priorURLs &&
              [[lastText dataUsingEncoding:NSUTF8StringEncoding] isEqual:[sample dataUsingEncoding:NSUTF8StringEncoding]], @"exact UTF-8 text route");
    AQModernSelect(uuid, @"one", payload);
    lateText(nil, @"遅延", nil); lateText(@[[NSURL fileURLWithPath:@"/tmp/late"]], nil, nil);
    NSCAssert(sends == priorSends + 1 && !owners[@"one"], @"both late callback variants ignored after cancel");
    AQModernSelect(uuid, @"one", payload);
    NSCAssert(requests == oldRequests + 1, @"retry reuses cached providers for file route");
    NSArray *expectedFiles = @[[NSURL fileURLWithPath:@"/tmp/fixture"], [NSURL fileURLWithPath:@"/tmp/second"]];
    providerCompletion(expectedFiles, nil, nil);
    NSCAssert(sends == priorSends + 2 && urlSends == priorURLs + 1 && textSends == priorTexts + 1 &&
              [lastURLs isEqual:expectedFiles], @"file route preserves complete URL array");
    AQModernSelect(uuid, @"one", payload);

    AQModernSelect(uuid, @"one", payload); providerCompletion(expectedFiles, sample, nil);
    NSCAssert(sends == priorSends + 2 && !owners[@"one"] && states.lastObject.unsignedIntegerValue == AQModernDecorationFailed,
              @"both text and URLs rejected");
    AQModernSelect(uuid, @"one", payload); providerCompletion(nil, nil, nil);
    NSCAssert(sends == priorSends + 2 && !owners[@"one"] && states.lastObject.unsignedIntegerValue == AQModernDecorationFailed,
              @"missing payload rejected");
    AQModernSelect(uuid, @"one", payload); providerCompletion(nil, sample, [NSError errorWithDomain:@"fixture" code:1 userInfo:nil]);
    NSCAssert(sends == priorSends + 2 && !owners[@"one"], @"provider error rejects otherwise valid text");
    AQModernSelect(uuid, @"one", payload); providerCompletion((NSArray<NSURL *> *)@[@"not a URL"], nil, nil);
    NSCAssert(sends == priorSends + 2 && !owners[@"one"], @"invalid URL array element rejected");
    AQModernSelect(uuid, @"one", payload); providerCompletion(nil, (NSString *)@42, nil);
    NSCAssert(sends == priorSends + 2 && !owners[@"one"], @"non-string text rejected");
    NSCAssert(requests == oldRequests + 1, @"failed retries do not repeat host request");
    disappear(payload);

    AQTestController *fresh = makeController(pickerClass); oldRequests = requests;
    devices[uuid] = @"<lost>"; AQModernSelect(uuid, nil, fresh); AQModernSelect(uuid, @"one", fresh);
    NSCAssert(requests == oldRequests && !owners[@"one"] && states.lastObject.unsignedIntegerValue == AQModernDecorationFailed, @"unknown/tombstone fails closed");
    devices[uuid] = @"one"; dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{ AQModernSelect(uuid, @"one", fresh); dispatch_semaphore_signal(done); });
    NSCAssert(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 2*NSEC_PER_SEC)) == 0 && requests == oldRequests, @"off-main ignored");
    AQModernSelect(uuid, @"one", fresh); NSCAssert(owners[@"one"], @"watchdog transfer active"); fresh.view.window = nil; flush(1.3);
    NSCAssert(!owners[@"one"] && !readyFlag, @"detached watchdog cleans up");
    // A changed picker class has no private Swift decoration or function offset dependency.
    AQModernSessions = [NSMapTable weakToStrongObjectsMapTable];
    AQModernTransfers = [NSMutableDictionary dictionary];
    portableStatuses = [NSMutableDictionary dictionary];
    AQPortableNavigation *portableNav = [AQPortableNavigation new];
    AQTestController *portable = [AQTestController new];
    portable.view = [AQTestView new]; portable.view.window = [NSObject new];
    portable.navigationController = portableNav; portableNav.topViewController = portable;
    appear(portable);
    NSCAssert([AQModernSessions objectForKey:portable] && readyFlag, @"capability-matched stock sheet needs no 17 picker class");
    devices[uuid] = @"one"; [owners removeAllObjects]; oldRequests = requests;
    AQPortableRoute([NSUUID UUID]); NSCAssert(requests == oldRequests, @"native UUID is untouched");
    AQPortableRoute(uuid); NSCAssert(requests == oldRequests + 1 && [portableStatuses[uuid] isEqual:@"準備中"], @"portable selection prepares shared items");
    satisfyRequest(); satisfyProvider();
    NSCAssert(owners[@"one"] && [lastURLs count] == 1, @"portable request reaches file sender");
    NSString *portableTransfer = lastID;
    event(portableTransfer, @"sending", @0.25);
    NSCAssert([portableStatuses[uuid] isEqual:@"送信中 25%"], @"progress uses native candidate label");
    event(portableTransfer, @"finished", nil);
    NSCAssert([portableStatuses[uuid] isEqual:@"送信済み"], @"completion uses native candidate label");
    flush(3.1); NSCAssert(!owners[@"one"], @"terminal reservation released");
    // A transport failure after partial progress must release the slot without reopening the sheet.
    AQModernSelect(uuid, @"one", portable); satisfyProvider();
    NSString *failedTransfer = lastID;
    event(failedTransfer, @"sending", @0.29); event(failedTransfer, @"failed", nil);
    NSCAssert(!owners[@"one"] && !AQModernTransfers[failedTransfer] && readyFlag, @"partial failure releases reservation and keeps selection ready");
    NSUInteger beforeRetry = sends, requestsBeforeRetry = requests;
    AQModernSelect(uuid, @"one", portable); satisfyProvider();
    NSString *retryTransfer = lastID;
    NSCAssert(sends == beforeRetry + 1 && requests == requestsBeforeRetry && ![retryTransfer isEqual:failedTransfer], @"retry reuses providers and starts a fresh transfer");
    event(failedTransfer, @"finished", nil);
    NSCAssert([owners[@"one"] isEqual:retryTransfer] && AQModernTransfers[retryTransfer], @"late failed-transfer callback cannot end the retry");
    event(retryTransfer, @"cancelled", nil);
    NSCAssert(!owners[@"one"] && !AQModernTransfers[retryTransfer], @"retry terminal releases its own slot");
    disappear(portable); NSCAssert(!readyFlag, @"portable dismissal stops discovery readiness");
    nativeDecorationAvailable = YES;
    AQTestController *native = makeController(pickerClass);
    [portableStatuses removeAllObjects];
    AQModernSelect(uuid, @"one", native); satisfyRequest(); satisfyProvider();
    NSString *nativeTransfer = [lastID copy];
    event(nativeTransfer, @"waiting", @"2468");
    NSCAssert([pins[@"one"] isEqual:@"2468"] && nativeDecorationUUID == uuid && nativeDecorationController == native,
              @"native decoration keeps the target controller, UUID and consent PIN");
    event(nativeTransfer, @"sending", nil);
    NSCAssert(nativeDecorationProgress == 0 && states.lastObject.unsignedIntegerValue == AQModernDecorationSending,
              @"accepted transfer with no fraction starts the native circle at zero");
    event(nativeTransfer, @"sending", @0.25);
    NSCAssert(nativeDecorationProgress == 0.25 && !portableStatuses.count, @"native circle receives the fraction without renaming the candidate");
    event(nativeTransfer, @"sending", @2.0);
    NSCAssert(nativeDecorationProgress == 1 && states.lastObject.unsignedIntegerValue == AQModernDecorationSending,
              @"100 percent remains sending until the transport reports completion");
    event(nativeTransfer, @"finished", nil);
    NSCAssert(states.lastObject.unsignedIntegerValue == AQModernDecorationSent && !AQModernTransfers[nativeTransfer], @"native completion ends once");
    NSUInteger nativeStates = states.count;
    event(nativeTransfer, @"sending", @0.1);
    NSCAssert(states.count == nativeStates, @"late progress cannot revive the native circle");
    flush(3.1);
    AQModernSelect(uuid, @"one", native); satisfyProvider();
    NSString *cancelledNative = [lastID copy];
    NSUUID *unowned = NSUUID.UUID;
    AQModernCancelNative18((__bridge void *)native, (__bridge void *)unowned);
    NSCAssert(AQModernTransfers[cancelledNative], @"native circle cancel cannot select another endpoint");
    AQModernCancelNative18((__bridge void *)native, (__bridge void *)uuid);
    NSCAssert(states.lastObject.unsignedIntegerValue == AQModernDecorationCancelled && !AQModernTransfers[cancelledNative], @"native circle cancel ends its sender");
    disappear(native);
    disappear([AQTestController new]); // Unrelated UIKit disappearance must not end a cache.
    puts("PASS modern integration coordinator");
} return 0; }
