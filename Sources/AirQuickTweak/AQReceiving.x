#import "AQReceiving.h"
#import "AQHookSignature.h"
#import "AQReceivingLegacy.h"
#import <dlfcn.h>
#import <math.h>

@interface AQReceivingBridge : NSObject
+ (instancetype)shared;
- (void)startReceiving;
- (void)stopReceiving;
- (void)refreshLocalIdentity;
- (void)cancelTransfer:(NSString *)identifier;
- (BOOL)aqClaimNativeCancel:(NSString *)identifier;
- (void)aqReleaseNativeTransfer:(NSString *)identifier;
- (void)aqAttachNativeTransfer:(NSString *)identifier;
- (void)respondToTransfer:(NSString *)identifier accept:(BOOL)accept destination:(NSURL *)destination;
@end

// Types match iOS 16.7.9 static metadata and iOS 17.0 runtime observations.
@interface AQClassroomTransfer : NSObject
- (instancetype)initWithAutoAccept:(BOOL)accept hideProgress:(BOOL)hidden senderName:(NSString *)name previewImageData:(NSData *)preview bundleID:(NSString *)bundle sourceBundleID:(NSString *)source itemsDescription:(NSString *)description fileURLs:(NSSet<NSURL *> *)urls resultHandler:(void (^)(NSString *, BOOL, NSError *))handler;
- (void)invalidate;
- (NSString *)identifier;
- (id)manager;
- (NSDictionary *)transferInfoDictionary;
@end
@interface AQClassroomManager : NSObject
@property(nonatomic, readonly) dispatch_queue_t dispatchQueue;
- (void)updateTransferWithIdentifier:(NSString *)identifier withState:(NSInteger)state information:(NSDictionary *)information completionHandler:(void (^)(BOOL, NSURL *, NSError *))completion;
@end

@interface AQReceivingTransferInfo : NSObject
@property(nonatomic) BOOL autoAccept, hideProgress;
@property(nonatomic, copy) NSString *senderName, *bundleID, *sourceBundleIdentifier, *itemsDescription;
@property(nonatomic, copy) NSData *previewImageData;
@property(nonatomic, copy) NSArray *files;
- (NSDictionary *)dictionaryRepresentation;
@end
@interface AQReceivingClientManager : NSObject
@property(nonatomic, weak) id delegate;
- (void)activate;
- (void)invalidate;
@end
@interface AQReceivingUTType : NSObject
+ (instancetype)typeWithFilenameExtension:(NSString *)extension;
- (NSString *)identifier;
@end

static NSString *AQReceivingFileType(NSURL *url) {
    if (url.hasDirectoryPath) return @"public.folder";
    NSString *extension = url.pathExtension;
    Class cls = NSClassFromString(@"UTType");
    const char *object[] = {"@"};
    if (!extension.length || !AQMethodMatchesSignature(object_getClass(cls), @selector(typeWithFilenameExtension:), "@", object, 1)) return @"public.data";
    id type = [(id)cls typeWithFilenameExtension:extension];
    if (!AQMethodMatchesSignature(object_getClass(type), @selector(identifier), "@", NULL, 0)) return @"public.data";
    id identifier = [type identifier];
    return [identifier isKindOfClass:NSString.class] && [identifier length] && ![identifier hasPrefix:@"dyn."] ? identifier : @"public.data";
}

static NSArray *AQReceivingFiles(NSSet<NSURL *> *urls) {
    NSMutableArray *files = [NSMutableArray array];
    for (NSURL *url in urls) [files addObject:@{@"FileName": url.lastPathComponent, @"FileType": AQReceivingFileType(url)}];
    return files;
}

@interface AQLegacyClassroomTransfer : NSObject {
    AQReceivingTransferInfo *_info;
    AQReceivingClientManager *_client;
    NSString *_identifier;
}
- (instancetype)initWithAutoAccept:(BOOL)accept hideProgress:(BOOL)hidden senderName:(NSString *)name previewImageData:(NSData *)preview bundleID:(NSString *)bundle sourceBundleID:(NSString *)source itemsDescription:(NSString *)description fileURLs:(NSSet<NSURL *> *)urls resultHandler:(void (^)(NSString *, BOOL, NSError *))handler;
- (NSString *)identifier;
- (id)manager;
- (NSDictionary *)transferInfoDictionary;
- (void)invalidate;
@end
@implementation AQLegacyClassroomTransfer
- (instancetype)initWithAutoAccept:(BOOL)accept hideProgress:(BOOL)hidden senderName:(NSString *)name previewImageData:(NSData *)preview bundleID:(NSString *)bundle sourceBundleID:(NSString *)source itemsDescription:(NSString *)description fileURLs:(NSSet<NSURL *> *)urls resultHandler:(void (^)(NSString *, BOOL, NSError *))handler {
    if (!(self = [super init])) return nil;
    Class info = NSClassFromString(@"CRKAirDropTransferInfo"), client = NSClassFromString(@"SFAirDropClassroomTransferManager");
    if (!AQReceivingLegacyClassesMatch(info, client)) return nil;
    _info = [info new];
    if (!_info) return nil;
    _info.autoAccept = NO; _info.hideProgress = NO;
    _info.senderName = name; _info.previewImageData = preview; _info.bundleID = bundle;
    _info.sourceBundleIdentifier = source; _info.itemsDescription = description;
    _info.files = AQReceivingFiles(urls);
    _identifier = NSUUID.UUID.UUIDString;
    _client = [client new];
    if (!_client) return nil;
    _client.delegate = self;
    // shortcut: activate connects asynchronously; verify iOS 15 consent/XPC ordering on device.
    [_client activate];
    return self;
}
- (NSString *)identifier { return _identifier; }
- (id)manager { return _client; }
- (NSDictionary *)transferInfoDictionary {
    id dictionary = [_info dictionaryRepresentation];
    return [dictionary isKindOfClass:NSDictionary.class] ? dictionary : nil;
}
- (void)invalidate {
    AQReceivingClientManager *client = _client;
    _client = nil;
    client.delegate = nil;
    [client invalidate];
}
- (void)dealloc { [self invalidate]; }
// The server hooks own consent; client notifications must not emit a second bridge response.
- (void)transferWithIdentifierWasAccepted:(NSString *)identifier {}
- (void)transferWithIdentifierWasDeclined:(NSString *)identifier {}
- (void)transferWithIdentifierWasDeclined:(NSString *)identifier withFailureReason:(NSUInteger)reason {}
@end

@interface AQIncoming : NSObject
@property(nonatomic, strong) AQClassroomTransfer *native;
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic, strong) NSURL *destination;
@property(nonatomic) int64_t total;
@property(nonatomic) NSUInteger fileCount;
@property(nonatomic, copy) NSSet<NSString *> *folderNames;
@property(nonatomic, copy) NSArray *folderTransferFiles;
@property(nonatomic) BOOL isURL;
@property(nonatomic) BOOL accepted;
@property(nonatomic) BOOL askReady;
@property(nonatomic) BOOL responded;
@property(nonatomic) BOOL declined;
@end
@implementation AQIncoming
@end

static NSMutableDictionary<NSString *, AQIncoming *> *incoming;
static id observer;
static BOOL receiving;
static void *AQClassroomFramework;
static __weak AQClassroomManager *server;
static NSMutableDictionary<NSString *, AQIncoming *> *nativeIDs;
static AQReceivingBridge *bridge(void) { return [NSClassFromString(@"AQNearbyBridge") shared]; }

static Class AQReceivingTransferClass(void) {
    Class cls = NSClassFromString(@"CRKConcreteSharingAirDropTransfer");
    if (!cls) {
        // ClassroomKit exists on iOS 16 but is not preloaded in the affected sharingd process.
        if (!AQClassroomFramework) AQClassroomFramework = dlopen("/System/Library/PrivateFrameworks/ClassroomKit.framework/ClassroomKit", RTLD_NOW | RTLD_LOCAL);
        cls = NSClassFromString(@"CRKConcreteSharingAirDropTransfer");
    }
    if (!cls) return AQReceivingLegacyClassesMatch(NSClassFromString(@"CRKAirDropTransferInfo"), NSClassFromString(@"SFAirDropClassroomTransferManager")) ? AQLegacyClassroomTransfer.class : Nil;
    const char *arguments[] = {@encode(BOOL), @encode(BOOL), "@", "@", "@", "@", "@", "@", "@?"};
    if (!AQMethodMatchesSignature(cls, @selector(initWithAutoAccept:hideProgress:senderName:previewImageData:bundleID:sourceBundleID:itemsDescription:fileURLs:resultHandler:), "@", arguments, 9) ||
        !AQMethodMatchesSignature(cls, @selector(identifier), "@", NULL, 0) ||
        !AQMethodMatchesSignature(cls, @selector(manager), "@", NULL, 0) ||
        !AQMethodMatchesSignature(cls, @selector(transferInfoDictionary), "@", NULL, 0) ||
        !AQMethodMatches(cls, @selector(invalidate), NULL, 0)) return Nil;
    return cls;
}

static void AQRemoveObserverIfIdle(void) {
    if (!receiving && incoming.count == 0 && observer) {
        [NSNotificationCenter.defaultCenter removeObserver:observer]; observer = nil;
    }
}
static void AQFinish(AQIncoming *transfer) {
    if (incoming[transfer.identifier] != transfer) return;
    [incoming removeObjectForKey:transfer.identifier];
    @synchronized (AQIncoming.class) {
        if (nativeIDs[transfer.native.identifier] == transfer) [nativeIDs removeObjectForKey:transfer.native.identifier];
        AQReceivingBridge *b = bridge();
        if ([b respondsToSelector:@selector(aqReleaseNativeTransfer:)]) [b aqReleaseNativeTransfer:transfer.identifier];
    }
    NSLog(@"AirQuick: receive invalidate-before id=%@", transfer.identifier);
    [transfer.native invalidate];
    NSLog(@"AirQuick: receive invalidate-after id=%@", transfer.identifier);
    AQRemoveObserverIfIdle();
}

static void AQRespondWhenReady(AQIncoming *transfer) {
    if (!transfer.accepted || !transfer.askReady || transfer.responded || !transfer.destination) return;
    transfer.responded = YES;
    [bridge() respondToTransfer:transfer.identifier accept:YES destination:transfer.destination];
}

// shortcut: classroom state mapping is from iOS 17.0 disassembly, verify the actual receive UI before shipping.
static void AQUpdate(AQIncoming *transfer, NSInteger state, NSDictionary *extra, BOOL terminal) {
    NSMutableDictionary *info = [transfer.native.transferInfoDictionary mutableCopy];
    if (!info) { [bridge() cancelTransfer:transfer.identifier]; AQFinish(transfer); return; }
    // iOS 17 omits FileType for nonexistent directory placeholders and drops the consent prompt.
    if (transfer.folderTransferFiles) info[@"Files"] = transfer.folderTransferFiles;
    [info addEntriesFromDictionary:extra ?: @{}];
    AQClassroomManager *manager;
    @synchronized (AQIncoming.class) { manager = server; }
    dispatch_queue_t queue = manager.dispatchQueue;
    if (state == 1) NSLog(@"AirQuick: receive ask id=%@ serverPresent=%d queuePresent=%d", transfer.identifier, manager != nil, queue != nil);
    if (!manager || !queue || !transfer.native.identifier) { NSLog(@"AirQuick: native receive manager unavailable"); [bridge() cancelTransfer:transfer.identifier]; AQFinish(transfer); return; }
    BOOL diagnostic = state == 1 || state == 3 || state == 4 || state == 5;
    BOOL accepted = transfer.accepted, askReady = transfer.askReady, responded = transfer.responded, destinationPresent = transfer.destination != nil;
    dispatch_async(queue, ^{
    if (diagnostic) NSLog(@"AirQuick: receive queue-entry id=%@ state=%ld accepted=%d askReady=%d responded=%d destinationPresent=%d", transfer.identifier, (long)state, accepted, askReady, responded, destinationPresent);
    [manager updateTransferWithIdentifier:transfer.native.identifier withState:state information:info completionHandler:^(BOOL success, NSURL *destination, NSError *error) {
        if (diagnostic) NSLog(@"AirQuick: receive completion id=%@ state=%ld success=%d hasError=%d", transfer.identifier, (long)state, success, error != nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (incoming[transfer.identifier] != transfer) return;
            if (!success || error) {
                NSError *reported = [error isKindOfClass:NSError.class] ? error : nil;
                NSLog(@"AirQuick: receive update failed id=%@ state=%ld success=%d errorDomain=%@ errorCode=%ld destinationClass=%@", transfer.identifier, (long)state, success, reported.domain ?: @"none", (long)reported.code, destination ? NSStringFromClass([destination class]) : @"nil");
                if (!transfer.responded) [bridge() respondToTransfer:transfer.identifier accept:NO destination:nil];
                else [bridge() cancelTransfer:transfer.identifier];
                AQFinish(transfer);
            } else if (terminal) AQFinish(transfer);
            else if (state == 1) {
                if (![destination isKindOfClass:NSURL.class] || !destination.isFileURL) {
                    NSLog(@"AirQuick: receive ask invalid destination id=%@ state=%ld destinationClass=%@", transfer.identifier, (long)state, destination ? NSStringFromClass([destination class]) : @"nil");
                    [bridge() respondToTransfer:transfer.identifier accept:NO destination:nil];
                    AQFinish(transfer);
                } else { if (!transfer.destination) transfer.destination = destination; transfer.askReady = YES; AQRespondWhenReady(transfer); }
            }
        });
    }];
    if (diagnostic) NSLog(@"AirQuick: receive call-returned id=%@ state=%ld", transfer.identifier, (long)state);
    });
}

static AQIncoming *AQOwnedNativeTransfer(NSString *identifier) {
    if (![identifier isKindOfClass:NSString.class]) return nil;
    @synchronized (AQIncoming.class) { return nativeIDs[identifier]; }
}

// Shares the native-ID lock with AQFinish, and the bridge arbiter linearizes
// cancellation versus publication without waiting on the main queue.
static BOOL AQAllowNativeCancel(NSString *nativeID, AQIncoming **owned) {
    @synchronized (AQIncoming.class) {
        AQIncoming *transfer = [nativeID isKindOfClass:NSString.class] ? nativeIDs[nativeID] : nil;
        if (owned) *owned = transfer;
        if (!transfer) return YES;
        AQReceivingBridge *b = bridge();
        return ![b respondsToSelector:@selector(aqClaimNativeCancel:)] || [b aqClaimNativeCancel:transfer.identifier];
    }
}

static void AQNativeResponse(AQIncoming *expected, NSString *nativeID, BOOL accepted, NSURL *destination) {
    if (!expected) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (incoming[expected.identifier] != expected || ![nativeID isEqual:expected.native.identifier]) return;
        @synchronized (AQIncoming.class) { if (nativeIDs[nativeID] != expected) return; }
        if (accepted) {
            if ([destination isKindOfClass:NSURL.class] && destination.isFileURL) expected.destination = destination;
            expected.accepted = YES;
            AQRespondWhenReady(expected);
        } else if (!expected.declined) {
            expected.declined = YES;
            if (!expected.responded) {
                expected.responded = YES;
                [bridge() respondToTransfer:expected.identifier accept:NO destination:nil];
            } else [bridge() cancelTransfer:expected.identifier];
        }
    });
}

static void AQForwardAccept(id identifier, id destination, dispatch_block_t original) {
    AQIncoming *ours = AQOwnedNativeTransfer(identifier);
    if (ours) NSLog(@"AirQuick: native receive response nativeID=%@ accepted=1 destinationClass=%@", identifier, destination ? NSStringFromClass([destination class]) : @"nil");
    original();
    if (ours) AQNativeResponse(ours, identifier, YES, destination);
}
static void AQForwardCancel(id identifier, NSUInteger reason, dispatch_block_t original) {
    AQIncoming *ours = nil;
    if (!AQAllowNativeCancel(identifier, &ours)) { NSLog(@"AirQuick: native receive cancel too-late=1"); return; }
    if (ours) NSLog(@"AirQuick: native receive response nativeID=%@ accepted=0 reason=%lu", identifier, (unsigned long)reason);
    original();
    if (ours) AQNativeResponse(ours, identifier, NO, nil);
}

@interface AQReceivingHookServer : NSObject
- (void)activate;
- (void)alertManager:(id)manager acceptingTransferWithRecordID:(id)identifier withDestinationURL:(id)destination shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)extract;
- (void)alertManager:(id)manager cancelingTransferWithRecordID:(id)identifier withFailureReason:(NSUInteger)reason;
@end
@interface AQReceivingHookManager : NSObject
- (void)alertManager:(id)manager acceptingTransferWithRecordID:(id)identifier withDestinationURL:(id)destination shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)extract;
- (void)alertManager:(id)manager cancelingTransferWithRecordID:(id)identifier withFailureReason:(NSUInteger)reason;
@end

%group AQReceiveServer
%hook AQReceivingHookServer
- (id)init {
    id instance = %orig;
    @synchronized (AQIncoming.class) { server = instance; }
    NSLog(@"AirQuick: receive server init captured=%d", instance != nil);
    return instance;
}
- (void)activate {
    @synchronized (AQIncoming.class) { server = (id)self; }
    NSLog(@"AirQuick: receive server activate captured=%d", self != nil);
    %orig;
}
- (void)alertManager:(id)manager acceptingTransferWithRecordID:(id)identifier withDestinationURL:(id)destination shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)extract {
    AQForwardAccept(identifier, destination, ^{
        %orig;
    });
}
- (void)alertManager:(id)manager cancelingTransferWithRecordID:(id)identifier withFailureReason:(NSUInteger)reason {
    AQForwardCancel(identifier, reason, ^{
        %orig;
    });
}
%end
%end

%group AQReceiveManager
%hook AQReceivingHookManager
- (void)alertManager:(id)manager acceptingTransferWithRecordID:(id)identifier withDestinationURL:(id)destination shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)extract {
    AQForwardAccept(identifier, destination, ^{
        %orig;
    });
}
- (void)alertManager:(id)manager cancelingTransferWithRecordID:(id)identifier withFailureReason:(NSUInteger)reason {
    AQForwardCancel(identifier, reason, ^{
        %orig;
    });
}
%end
%end

static void AQInstallReceiveHooks(Class cls, Class receiver) {
    if (cls) {
        %init(AQReceiveServer, AQReceivingHookServer = cls);
    }
    // The normal delegate receives user responses even before Classroom's XPC connection exists.
    const char *acceptArgs[] = {"@", "@", "@", @encode(BOOL)}, *cancelArgs[] = {"@", "@", @encode(NSUInteger)};
    BOOL fallback = AQMethodMatchesSignature(receiver, @selector(alertManager:acceptingTransferWithRecordID:withDestinationURL:shouldExtractMediaFromPhotosBundlesForRecordID:), "v", acceptArgs, 4) &&
        AQMethodMatchesSignature(receiver, @selector(alertManager:cancelingTransferWithRecordID:withFailureReason:), "v", cancelArgs, 3);
    if (fallback) {
        %init(AQReceiveManager, AQReceivingHookManager = receiver);
    }
    NSLog(@"AirQuick: receive hook install classPresent=%d fallbackInstalled=%d", cls != Nil, fallback);
}

#ifndef AQ_RECEIVING_TEST
%ctor {
    if (![NSProcessInfo.processInfo.processName isEqualToString:@"sharingd"]) return;
    AQInstallReceiveHooks(NSClassFromString(@"SDAirDropClassroomTransferManager"), NSClassFromString(@"SDAirDropReceiveManager"));
}
#else
static NSUInteger AQTestOriginalAcceptCount, AQTestOriginalCancelCount;
@implementation AQReceivingHookServer
- (id)init { return [super init]; }
- (void)activate {}
- (void)alertManager:(id)manager acceptingTransferWithRecordID:(id)identifier withDestinationURL:(id)destination shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)extract { AQTestOriginalAcceptCount++; }
- (void)alertManager:(id)manager cancelingTransferWithRecordID:(id)identifier withFailureReason:(NSUInteger)reason { AQTestOriginalCancelCount++; }
@end
@implementation AQReceivingHookManager
- (void)alertManager:(id)manager acceptingTransferWithRecordID:(id)identifier withDestinationURL:(id)destination shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)extract { AQTestOriginalAcceptCount++; }
- (void)alertManager:(id)manager cancelingTransferWithRecordID:(id)identifier withFailureReason:(NSUInteger)reason { AQTestOriginalCancelCount++; }
@end
static AQReceivingHookServer *AQTestServer;
static AQReceivingHookManager *AQTestReceiver;
static void AQReceivingTestPrepareHooks(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        AQTestServer = [AQReceivingHookServer new];
        AQTestReceiver = [AQReceivingHookManager new];
        AQInstallReceiveHooks(AQReceivingHookServer.class, AQReceivingHookManager.class);
    });
}
void AQReceivingTestSetServer(id instance) { AQReceivingTestPrepareHooks(); server = instance; }
void AQReceivingTestRespond(NSString *nativeID, BOOL accepted, NSURL *destination) {
    AQIncoming *owned = AQOwnedNativeTransfer(nativeID);
    if (owned) AQNativeResponse(owned, nativeID, accepted, destination);
}
void (^AQReceivingTestCaptureResponse(NSString *nativeID, BOOL accepted))(void) {
    AQIncoming *captured = AQOwnedNativeTransfer(nativeID);
    return [^{ AQNativeResponse(captured, nativeID, accepted, nil); } copy];
}
void AQReceivingTestServerAccept(NSString *nativeID, NSURL *destination) {
    AQReceivingTestPrepareHooks();
    [AQTestServer alertManager:nil acceptingTransferWithRecordID:nativeID withDestinationURL:destination shouldExtractMediaFromPhotosBundlesForRecordID:NO];
}
NSUInteger AQReceivingTestOriginalAcceptCalls(void) { return AQTestOriginalAcceptCount; }
NSUInteger AQReceivingTestOriginalCancelCalls(void) { return AQTestOriginalCancelCount; }
void AQReceivingTestReceiveAccept(NSString *nativeID, NSURL *destination) {
    AQReceivingTestPrepareHooks();
    [AQTestReceiver alertManager:nil acceptingTransferWithRecordID:nativeID withDestinationURL:destination shouldExtractMediaFromPhotosBundlesForRecordID:NO];
}
BOOL AQReceivingTestReceiveCancel(NSString *nativeID) {
    AQReceivingTestPrepareHooks();
    NSUInteger before = AQTestOriginalCancelCount;
    [AQTestReceiver alertManager:nil cancelingTransferWithRecordID:nativeID withFailureReason:0];
    return AQTestOriginalCancelCount != before;
}
BOOL AQReceivingTestServerCancel(NSString *nativeID) {
    AQReceivingTestPrepareHooks();
    NSUInteger before = AQTestOriginalCancelCount;
    [AQTestServer alertManager:nil cancelingTransferWithRecordID:nativeID withFailureReason:0];
    return AQTestOriginalCancelCount != before;
}
#endif

static void AQConsent(NSDictionary *event) {
    NSString *identifier = event[@"id"], *name = event[@"deviceName"], *pin = event[@"pin"];
    NSString *kind = event[@"kind"], *title = event[@"textDescription"];
    NSArray *files = event[@"files"];
    if (![identifier isKindOfClass:NSString.class] || !identifier.length) { NSLog(@"AirQuick: receive consent invalidID"); return; }
    if (incoming[identifier]) { NSLog(@"AirQuick: receive consent duplicate id=%@", identifier); return; }
    Class cls = AQReceivingTransferClass();
    BOOL isURL = [kind isEqual:@"url"];
    BOOL isFile = [kind isEqual:@"files"] || [kind isEqual:@"text"];
    BOOL valid = cls && [name isKindOfClass:NSString.class] && [pin isKindOfClass:NSString.class] && pin.length == 4 && [pin rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound && [files isKindOfClass:NSArray.class] && ((isURL && files.count == 0 && [title isKindOfClass:NSString.class] && [title lengthOfBytesUsingEncoding:NSUTF8StringEncoding] <= 1024) || (isFile && files.count > 0));
    NSMutableSet *urls = [NSMutableSet set];
    NSMutableSet *folders = [NSMutableSet set];
    int64_t total = 0;
    if (valid) for (id item in files) {
        if (![item isKindOfClass:NSDictionary.class]) { valid = NO; break; }
        NSString *file = item[@"name"]; NSNumber *size = item[@"size"];
        if (![file isKindOfClass:NSString.class] || !file.length || ![file.lastPathComponent isEqual:file] || [file isEqual:@"."] || [file isEqual:@".."] || [file rangeOfString:@"\\"].location != NSNotFound || ![size isKindOfClass:NSNumber.class] || size.longLongValue < 0 || INT64_MAX / 2 - total < size.longLongValue) { valid = NO; break; }
        total += size.longLongValue;
        NSString *path = [@"/var/mobile/Downloads/AirQuick" stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSString *parent = item[@"parentFolder"] ?: @"";
        if (![parent isKindOfClass:NSString.class]) { valid = NO; break; }
        if (parent.length) {
            NSString *top = [parent componentsSeparatedByString:@"/"].firstObject;
            if (!top.length || [top isEqual:@"."] || [top isEqual:@".."] || [top containsString:@"\\"]) { valid = NO; break; }
            if ([folders containsObject:top]) continue;
            [folders addObject:top];
            [urls addObject:[NSURL fileURLWithPath:[path stringByAppendingPathComponent:top] isDirectory:YES]];
        } else {
            [urls addObject:[NSURL fileURLWithPath:[path stringByAppendingPathComponent:file] isDirectory:NO]];
        }
    }
    NSLog(@"AirQuick: receive consent id=%@ classPresent=%d metadataValid=%d", identifier, cls != Nil, valid);
    if (!valid) { [bridge() respondToTransfer:identifier accept:NO destination:nil]; return; }
    AQIncoming *transfer = [AQIncoming new];
    transfer.folderNames = folders;
    if (folders.count) transfer.folderTransferFiles = AQReceivingFiles(urls);
    transfer.identifier = identifier; transfer.total = total; transfer.fileCount = files.count; transfer.isURL = isURL;
    NSString *sender = [NSString stringWithFormat:@"%@ (PIN: %@)", name, pin];
    transfer.native = [[cls alloc] initWithAutoAccept:NO hideProgress:NO senderName:sender previewImageData:nil bundleID:@"com.apple.DocumentsApp" sourceBundleID:nil itemsDescription:isURL ? @"リンク" : sender fileURLs:urls resultHandler:^(NSString *nativeID, BOOL accepted, NSError *error) {}];
    NSLog(@"AirQuick: receive native create id=%@ created=%d hasNativeID=%d", identifier, transfer.native != nil, transfer.native.identifier != nil);
    if (!transfer.native) { [bridge() respondToTransfer:identifier accept:NO destination:nil]; return; }
    NSString *nativeID = transfer.native.identifier;
    if (![nativeID isKindOfClass:NSString.class] || !nativeID.length) {
        [bridge() respondToTransfer:identifier accept:NO destination:nil]; [transfer.native invalidate]; return;
    }
    BOOL duplicate = NO;
    @synchronized (AQIncoming.class) {
        if (!nativeIDs) nativeIDs = [NSMutableDictionary dictionary];
        duplicate = nativeIDs[nativeID] != nil;
        if (!duplicate) {
            nativeIDs[nativeID] = transfer;
            AQReceivingBridge *b = bridge();
            if ([b respondsToSelector:@selector(aqAttachNativeTransfer:)]) [b aqAttachNativeTransfer:identifier];
        }
    }
    if (duplicate) {
        NSLog(@"AirQuick: receive duplicate native identifier rejected");
        [bridge() respondToTransfer:identifier accept:NO destination:nil]; [transfer.native invalidate]; return;
    }
    incoming[identifier] = transfer;
    AQUpdate(transfer, 1, @{@"TotalBytes": @(total)}, NO);
}

void AQStartReceiving(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (receiving) return;
        receiving = YES; if (!incoming) incoming = [NSMutableDictionary dictionary];
        if (!observer) observer = [NSNotificationCenter.defaultCenter addObserverForName:@"AQTransferChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            NSDictionary *event = note.userInfo;
            if (![event[@"direction"] isEqual:@"incoming"]) return;
            NSString *state = event[@"state"], *identifier = event[@"id"];
            if ([state isEqual:@"consent"]) {
                if (receiving) AQConsent(event);
                else if ([identifier isKindOfClass:NSString.class]) [bridge() respondToTransfer:identifier accept:NO destination:nil];
                return;
            }
            AQIncoming *transfer = [identifier isKindOfClass:NSString.class] ? incoming[identifier] : nil;
            if (!transfer) return;
            if ([state isEqual:@"receiving"]) {
                if (!transfer.responded || !transfer.accepted) return;
                double progress = [event[@"progress"] doubleValue];
                if (isfinite(progress)) AQUpdate(transfer, 2, @{@"TotalBytes": @(transfer.total), @"BytesCopied": @((int64_t)(fmax(0, fmin(1, progress)) * transfer.total))}, NO);
            } else if ([state isEqual:@"finished"]) {
                NSArray *urls = event[@"urls"];
                BOOL valid = transfer.responded && transfer.accepted && [urls isKindOfClass:NSArray.class] && urls.count == (transfer.isURL ? 1 : transfer.fileCount);
                if (valid) for (id item in urls) {
                    if (![item isKindOfClass:NSURL.class]) { valid = NO; break; }
                    NSURL *url = item;
                    if (transfer.isURL) {
                        NSString *scheme = url.scheme.lowercaseString;
                        if (url.isFileURL || !url.host.length || !([scheme isEqual:@"http"] || [scheme isEqual:@"https"]) || [url.absoluteString lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 4 * 1024 * 1024) { valid = NO; break; }
                    } else if (!url.isFileURL) { valid = NO; break; }
                }
                // Hand the native receiver one URL per selected folder, not
                // individual descendants which Files would flatten on import.
                if (valid && transfer.folderNames.count) {
                    NSURL *base = transfer.destination.URLByStandardizingPath;
                    NSString *prefix = [base.path stringByAppendingString:@"/"];
                    NSMutableOrderedSet *items = [NSMutableOrderedSet orderedSet];
                    for (NSURL *url in urls) {
                        NSString *path = url.URLByStandardizingPath.path;
                        if (![path hasPrefix:prefix]) { valid = NO; break; }
                        NSArray *parts = [[path substringFromIndex:prefix.length] pathComponents];
                        if (parts.count == 1) [items addObject:url];
                        else if ([transfer.folderNames containsObject:parts.firstObject]) {
                            [items addObject:[base URLByAppendingPathComponent:parts.firstObject isDirectory:YES]];
                        } else { valid = NO; break; }
                    }
                    urls = items.array;
                }
                if (valid) AQUpdate(transfer, 5, @{@"Items": urls}, YES);
                else {
                    if (!transfer.responded) [bridge() respondToTransfer:identifier accept:NO destination:nil];
                    else [bridge() cancelTransfer:identifier];
                    AQUpdate(transfer, 4, @{@"Error": [NSError errorWithDomain:@"AirQuick" code:1 userInfo:nil]}, YES);
                }
            } else if ([state isEqual:@"failed"]) {
                if (transfer.declined) AQUpdate(transfer, 3, nil, YES);
                else AQUpdate(transfer, 4, @{@"Error": [NSError errorWithDomain:@"AirQuick" code:2 userInfo:nil]}, YES);
            } else if ([state isEqual:@"cancelled"]) {
                AQUpdate(transfer, 3, nil, YES);
            }
        }];
        [bridge() startReceiving];
    });
}

void AQRefreshReceivingIdentity(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (receiving) [bridge() refreshLocalIdentity];
    });
}

void AQStopReceiving(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!receiving) return;
        receiving = NO;
        [bridge() stopReceiving];
        for (AQIncoming *transfer in [incoming.allValues copy]) {
            AQReceivingBridge *b = bridge();
            BOOL cancel = ![b respondsToSelector:@selector(aqClaimNativeCancel:)] || [b aqClaimNativeCancel:transfer.identifier];
            if (!cancel) continue; // Publication won: retain the observer until state 5/4 completes.
            [b cancelTransfer:transfer.identifier];
            AQFinish(transfer);
        }
        AQRemoveObserverIfIdle();
    });
}
