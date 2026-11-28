#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#include <assert.h>

static Class modernClass, infoClass, clientClass, utiClass;
static NSUInteger loads, infoCreations, clientCreations, clientActivations, clientInvalidations, clientDeallocations, clientUpdates;
static NSUInteger utiCalls, cancellations;
static int frameworkHandle;
static Class AQFixtureClassFromString(NSString *name);
static void *AQFixtureDlopen(const char *path, int flags);
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    *original = method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
}
#define AQ_RECEIVING_TEST 1
#define NSClassFromString AQFixtureClassFromString
#define dlopen AQFixtureDlopen
#import "AQReceiving.inc"
#undef dlopen
#undef NSClassFromString

static Class AQFixtureClassFromString(NSString *name) {
    if ([name isEqual:@"CRKConcreteSharingAirDropTransfer"]) return modernClass;
    if ([name isEqual:@"CRKAirDropTransferInfo"]) return infoClass;
    if ([name isEqual:@"SFAirDropClassroomTransferManager"]) return clientClass;
    if ([name isEqual:@"UTType"]) return utiClass;
    return NSClassFromString(name);
}
static void *AQFixtureDlopen(const char *path, int flags) {
    assert(!strcmp(path, "/System/Library/PrivateFrameworks/ClassroomKit.framework/ClassroomKit"));
    assert(flags == (RTLD_NOW | RTLD_LOCAL));
    loads++;
    return &frameworkHandle;
}

static NSMutableArray<NSDictionary *> *responses, *updates;
static void (^pendingAsk)(BOOL, NSURL *, NSError *);
static BOOL holdAsk, failInfoInit, failClientInit, badDictionary;
@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
@end
@implementation AQNearbyBridge
+ (instancetype)shared { static AQNearbyBridge *instance; if (!instance) instance = [self new]; return instance; }
- (void)startReceiving {}
- (void)stopReceiving {}
- (void)cancelTransfer:(NSString *)identifier { cancellations++; }
- (void)respondToTransfer:(NSString *)identifier accept:(BOOL)accept destination:(NSURL *)destination {
    [responses addObject:@{@"id": identifier, @"accept": @(accept), @"destination": destination ?: NSNull.null}];
}
@end

@interface AQLegacyInfoFixture : NSObject
@property(nonatomic) BOOL autoAccept, hideProgress;
@property(nonatomic, copy) NSString *senderName, *bundleID, *sourceBundleIdentifier, *itemsDescription;
@property(nonatomic, copy) NSData *previewImageData;
@property(nonatomic, copy) NSArray *files;
- (NSDictionary *)dictionaryRepresentation;
@end
static __weak AQLegacyInfoFixture *latestInfo;
@implementation AQLegacyInfoFixture
- (instancetype)init { if (failInfoInit) return nil; if ((self = [super init])) { infoCreations++; latestInfo = self; } return self; }
- (NSDictionary *)dictionaryRepresentation {
    if (badDictionary) return (id)@"not a dictionary";
    NSMutableDictionary *dictionary = [@{@"AutoAccept": @(self.autoAccept), @"HideProgress": @(self.hideProgress), @"SenderName": self.senderName ?: @"",
             @"BundleID": self.bundleID ?: @"", @"ItemsDescription": self.itemsDescription ?: @""} mutableCopy];
    if (self.files.count) dictionary[@"Files"] = self.files;
    return dictionary;
}
@end

@interface AQLegacyClientFixture : NSObject
@property(nonatomic, weak) id delegate;
@end
static __weak AQLegacyClientFixture *latestClient;
@implementation AQLegacyClientFixture
- (instancetype)init { if (failClientInit) return nil; if ((self = [super init])) { clientCreations++; latestClient = self; } return self; }
- (void)activate { assert(self.delegate); clientActivations++; }
- (void)invalidate { clientInvalidations++; }
- (void)dealloc { clientDeallocations++; }
- (void)updateTransferWithIdentifier:(id)identifier withState:(NSInteger)state information:(id)information completionHandler:(void (^)(BOOL, NSURL *, NSError *))completion {
    clientUpdates++;
    assert(!"The fallback must reuse the captured server update path, not duplicate client updates");
}
@end

@interface AQLegacyUTTypeFixture : NSObject
@property(nonatomic, copy) NSString *identifier;
+ (instancetype)typeWithFilenameExtension:(NSString *)extension;
@end
@implementation AQLegacyUTTypeFixture
+ (instancetype)typeWithFilenameExtension:(NSString *)extension {
    utiCalls++;
    if ([extension isEqual:@"unknown"]) return nil;
    AQLegacyUTTypeFixture *type = [self new];
    type.identifier = [extension isEqual:@"txt"] ? @"public.plain-text" : [extension isEqual:@"dynamic"] ? @"dyn.fixture" : @"";
    return type;
}
@end
@interface AQBadUTTypeFixture : NSObject @end
@implementation AQBadUTTypeFixture
+ (NSInteger)typeWithFilenameExtension:(NSString *)extension { assert(!"Wrong ABI must not be called"); return 0; }
@end

@interface AQModernTransferFixture : NSObject
@end
@implementation AQModernTransferFixture
- (instancetype)initWithAutoAccept:(BOOL)accept hideProgress:(BOOL)hidden senderName:(id)name previewImageData:(id)preview bundleID:(id)bundle sourceBundleID:(id)source itemsDescription:(id)description fileURLs:(id)urls resultHandler:(void (^)(NSString *, BOOL, NSError *))handler { assert(!"Selection must not instantiate modern transfer"); return self; }
- (id)identifier { return nil; }
- (id)manager { return nil; }
- (id)transferInfoDictionary { return nil; }
- (void)invalidate {}
@end

@interface AQLegacyServerFixture : NSObject @end
@implementation AQLegacyServerFixture
- (dispatch_queue_t)dispatchQueue { return dispatch_get_main_queue(); }
- (void)updateTransferWithIdentifier:(NSString *)identifier withState:(NSInteger)state information:(NSDictionary *)information completionHandler:(void (^)(BOOL, NSURL *, NSError *))completion {
    [updates addObject:@{@"identifier": identifier, @"state": @(state), @"information": information}];
    if (state == 1 && holdAsk) pendingAsk = [completion copy];
    else completion(YES, [NSURL fileURLWithPath:@"/tmp/airquick-legacy-tests" isDirectory:YES], nil);
}
@end

static Class AQOverrideType(Class superclass, NSString *selectorName, const char *encoding) {
    static NSUInteger index;
    NSString *name = [NSString stringWithFormat:@"AQLegacyBadABI%lu", (unsigned long)++index];
    Class cls = objc_allocateClassPair(superclass, name.UTF8String, 0);
    SEL selector = NSSelectorFromString(selectorName);
    Method method = class_getInstanceMethod(superclass, selector);
    assert(cls && method && class_addMethod(cls, selector, method_getImplementation(method), encoding));
    objc_registerClassPair(cls);
    return cls;
}
static void AQResetClasses(void) {
    modernClass = Nil; infoClass = AQLegacyInfoFixture.class; clientClass = AQLegacyClientFixture.class; utiClass = AQLegacyUTTypeFixture.class;
    AQClassroomFramework = NULL; loads = 0;
}
static void flush(void) { for (NSUInteger i = 0; i < 4; i++) [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.005]]; }
static void emit(NSDictionary *event) { [NSNotificationCenter.defaultCenter postNotificationName:@"AQTransferChanged" object:nil userInfo:event]; flush(); }
static NSDictionary *AQAsk(NSString *identifier, NSArray<NSString *> *names) {
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *name in names) [files addObject:@{@"name": name, @"size": @1}];
    return @{@"direction": @"incoming", @"state": @"consent", @"id": identifier, @"deviceName": @"Android", @"pin": @"1234", @"kind": @"files", @"files": files};
}
static void AQTerminal(NSString *identifier, NSString *state) {
    emit(@{@"direction": @"incoming", @"state": state, @"id": identifier});
}

int main(void) { @autoreleasepool {
    responses = [NSMutableArray array]; updates = [NSMutableArray array];
    AQResetClasses();
    Class selected = AQReceivingTransferClass();
    assert(selected && selected != AQModernTransferFixture.class && loads == 1);
    assert(infoCreations == 0 && clientCreations == 0 && !utiCalls);
    assert(AQReceivingTransferClass() == selected && loads == 1);

    NSArray<NSDictionary *> *badInfoTypes = @[
        @{@"setAutoAccept:": @"v24@0:8@16"}, @{@"setHideProgress:": @"v24@0:8@16"},
        @{@"setSenderName:": @"v20@0:8B16"}, @{@"setFiles:": @"v20@0:8B16"},
        @{@"dictionaryRepresentation": @"q16@0:8"}
    ];
    for (NSDictionary *override in badInfoTypes) {
        AQResetClasses(); NSString *selector = override.allKeys.firstObject;
        infoClass = AQOverrideType(AQLegacyInfoFixture.class, selector, [override[selector] UTF8String]);
        assert(!AQReceivingTransferClass());
    }
    NSArray<NSDictionary *> *badClientTypes = @[
        @{@"setDelegate:": @"v20@0:8B16"}, @{@"activate": @"@16@0:8"}, @{@"invalidate": @"@16@0:8"},
        @{@"updateTransferWithIdentifier:withState:information:completionHandler:": @"v48@0:8@16i24@32@?40"}
    ];
    for (NSDictionary *override in badClientTypes) {
        AQResetClasses(); NSString *selector = override.allKeys.firstObject;
        clientClass = AQOverrideType(AQLegacyClientFixture.class, selector, [override[selector] UTF8String]);
        assert(!AQReceivingTransferClass());
    }
    AQResetClasses(); infoClass = Nil; assert(!AQReceivingTransferClass());
    AQResetClasses(); clientClass = Nil; assert(!AQReceivingTransferClass());
    AQResetClasses(); modernClass = AQModernTransferFixture.class;
    assert(AQReceivingTransferClass() == modernClass && loads == 0);
    modernClass = AQOverrideType(AQModernTransferFixture.class, @"identifier", "q16@0:8");
    assert(!AQReceivingTransferClass() && loads == 0);
    assert(infoCreations == 0 && clientCreations == 0);

    AQResetClasses();
    AQLegacyServerFixture *serverFixture = [AQLegacyServerFixture new]; AQReceivingTestSetServer(serverFixture);
    AQStartReceiving(); flush();
    emit(AQAsk(@"legacy-files", @[@"known.txt", @"README", @"mystery.unknown", @"custom.dynamic", @"empty.empty"]));
    assert(updates.count == 1 && [updates.lastObject[@"state"] integerValue] == 1 && responses.count == 0);
    assert(infoCreations == 1 && clientCreations == 1 && clientActivations == 1 && clientInvalidations == 0 && clientUpdates == 0);
    assert(latestInfo && !latestInfo.autoAccept && !latestInfo.hideProgress && [latestInfo.senderName containsString:@"1234"]);
    assert([latestInfo.bundleID isEqual:@"com.apple.DocumentsApp"] && !latestInfo.sourceBundleIdentifier);
    assert(latestInfo.files.count == 5);
    NSMutableDictionary *types = [NSMutableDictionary dictionary];
    for (id item in latestInfo.files) { assert([item isKindOfClass:NSDictionary.class] && [item count] == 2); types[item[@"FileName"]] = item[@"FileType"]; }
    assert([types[@"known.txt"] isEqual:@"public.plain-text"] && [types[@"README"] isEqual:@"public.data"] &&
           [types[@"mystery.unknown"] isEqual:@"public.data"] && [types[@"custom.dynamic"] isEqual:@"public.data"] && [types[@"empty.empty"] isEqual:@"public.data"]);
    AQIncoming *transfer = incoming[@"legacy-files"];
    NSString *nativeID = [transfer.native.identifier copy];
    assert([[NSUUID alloc] initWithUUIDString:nativeID] && latestClient.delegate == (id)transfer.native && transfer.native.manager == latestClient);
    [latestClient.delegate transferWithIdentifierWasAccepted:nativeID];
    [latestClient.delegate transferWithIdentifierWasDeclined:nativeID];
    [latestClient.delegate transferWithIdentifierWasDeclined:nativeID withFailureReason:1];
    flush(); assert(responses.count == 0 && incoming.count == 1);
    AQReceivingTestServerAccept(nativeID, nil); flush();
    assert(responses.count == 1 && [responses.lastObject[@"accept"] boolValue] && [responses.lastObject[@"id"] isEqual:@"legacy-files"]);
    NSMutableArray *finishedURLs = [NSMutableArray array];
    for (NSString *name in types) [finishedURLs addObject:[NSURL fileURLWithPath:[@"/tmp/airquick-legacy-tests" stringByAppendingPathComponent:name]]];
    emit(@{@"direction": @"incoming", @"state": @"finished", @"id": @"legacy-files", @"urls": finishedURLs});
    assert([updates.lastObject[@"state"] integerValue] == 5 && incoming.count == 0 && clientInvalidations == 1);
    transfer = nil; flush(); assert(!latestClient && clientDeallocations == 1);

    holdAsk = YES;
    NSUInteger beforeResponses = responses.count;
    emit(AQAsk(@"legacy-wait", @[@"wait.txt"]));
    transfer = incoming[@"legacy-wait"]; nativeID = transfer.native.identifier;
    assert(pendingAsk && !transfer.askReady && !transfer.accepted);
    AQReceivingTestServerAccept(nativeID, [NSURL fileURLWithPath:@"/tmp/airquick-legacy-tests" isDirectory:YES]); flush();
    assert(responses.count == beforeResponses && transfer.accepted && !transfer.responded);
    pendingAsk(YES, [NSURL fileURLWithPath:@"/tmp/airquick-legacy-tests" isDirectory:YES], nil); pendingAsk = nil; flush();
    assert(responses.count == beforeResponses + 1 && [responses.lastObject[@"accept"] boolValue]);
    holdAsk = NO; AQTerminal(@"legacy-wait", @"cancelled"); transfer = nil;
    assert(clientInvalidations == 2);

    emit(AQAsk(@"legacy-reject", @[@"reject.txt"]));
    transfer = incoming[@"legacy-reject"]; nativeID = transfer.native.identifier; beforeResponses = responses.count;
    assert(AQReceivingTestServerCancel(nativeID)); flush();
    assert(responses.count == beforeResponses + 1 && ![responses.lastObject[@"accept"] boolValue]);
    AQTerminal(@"legacy-reject", @"failed"); transfer = nil;
    assert([updates.lastObject[@"state"] integerValue] == 3 && clientInvalidations == 3 && incoming.count == 0);

    NSUInteger urlUTICalls = utiCalls, urlInvalidations = clientInvalidations;
    beforeResponses = responses.count; holdAsk = YES;
    emit(@{@"direction": @"incoming", @"state": @"consent", @"id": @"legacy-url", @"deviceName": @"Android", @"pin": @"1234",
           @"kind": @"url", @"files": @[], @"textDescription": @"untrusted link title"});
    transfer = incoming[@"legacy-url"]; nativeID = transfer.native.identifier;
    assert(transfer && transfer.isURL && pendingAsk && !transfer.askReady && !transfer.accepted && responses.count == beforeResponses);
    assert(latestInfo.files.count == 0 && [latestInfo.itemsDescription isEqual:@"リンク"] && !latestInfo.autoAccept && !latestInfo.hideProgress);
    assert([updates.lastObject[@"state"] integerValue] == 1 && !updates.lastObject[@"information"][@"Files"] && !updates.lastObject[@"information"][@"Items"] && utiCalls == urlUTICalls);
    AQReceivingTestServerAccept(nativeID, nil); flush();
    assert(transfer.accepted && !transfer.responded && responses.count == beforeResponses);
    NSURL *urlDestination = [NSURL fileURLWithPath:@"/tmp/airquick-legacy-tests" isDirectory:YES];
    pendingAsk(YES, urlDestination, nil); pendingAsk = nil; holdAsk = NO; flush();
    assert(responses.count == beforeResponses + 1 && [responses.lastObject[@"accept"] boolValue] &&
           [responses.lastObject[@"id"] isEqual:@"legacy-url"] && [responses.lastObject[@"destination"] isEqual:urlDestination]);
    NSURL *link = [NSURL URLWithString:@"https://example.invalid/legacy-link"];
    emit(@{@"direction": @"incoming", @"state": @"finished", @"id": @"legacy-url", @"urls": @[link]});
    assert([updates.lastObject[@"state"] integerValue] == 5 && [updates.lastObject[@"information"][@"Items"] isEqual:@[link]] &&
           !updates.lastObject[@"information"][@"Files"] && clientInvalidations == urlInvalidations + 1 && incoming.count == 0 && utiCalls == urlUTICalls);
    transfer = nil; flush(); assert(!latestClient);

    utiClass = AQBadUTTypeFixture.class; NSUInteger beforeUTI = utiCalls;
    emit(AQAsk(@"legacy-bad-uti-abi", @[@"safe.txt"]));
    assert(utiCalls == beforeUTI && [latestInfo.files.firstObject[@"FileType"] isEqual:@"public.data"]);
    AQTerminal(@"legacy-bad-uti-abi", @"cancelled");
    utiClass = Nil;
    emit(AQAsk(@"legacy-no-uti", @[@"safe.txt"]));
    assert([latestInfo.files.firstObject[@"FileType"] isEqual:@"public.data"]);
    AQTerminal(@"legacy-no-uti", @"cancelled");
    utiClass = AQOverrideType(AQLegacyUTTypeFixture.class, @"identifier", "q16@0:8");
    assert([AQReceivingFileType([NSURL fileURLWithPath:@"/tmp/known.txt"]) isEqual:@"public.data"]);

    NSUInteger beforeClientCreations = clientCreations, beforeUpdates = updates.count;
    beforeResponses = responses.count; failInfoInit = YES;
    emit(AQAsk(@"legacy-info-init-failed", @[@"safe.txt"])); failInfoInit = NO;
    assert(responses.count == beforeResponses + 1 && ![responses.lastObject[@"accept"] boolValue] &&
           clientCreations == beforeClientCreations && updates.count == beforeUpdates && incoming.count == 0);
    beforeResponses = responses.count; NSUInteger beforeActivations = clientActivations;
    failClientInit = YES;
    emit(AQAsk(@"legacy-client-init-failed", @[@"safe.txt"])); failClientInit = NO;
    assert(responses.count == beforeResponses + 1 && ![responses.lastObject[@"accept"] boolValue] &&
           clientActivations == beforeActivations && updates.count == beforeUpdates && incoming.count == 0);
    NSUInteger beforeInvalidations = clientInvalidations, beforeCancellations = cancellations;
    badDictionary = YES;
    emit(AQAsk(@"legacy-bad-dictionary", @[@"safe.txt"])); badDictionary = NO;
    assert(clientInvalidations == beforeInvalidations + 1 && cancellations == beforeCancellations + 1 && incoming.count == 0);
    AQStopReceiving(); flush();
    assert(incoming.count == 0 && clientUpdates == 0 && responses.count > 0);
    puts("AQReceiving legacy metadata, ABI guards, UTI normalization, client lifecycle and consent tests PASS");
} return 0; }
