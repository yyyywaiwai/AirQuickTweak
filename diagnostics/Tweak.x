#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <sys/utsname.h>
#import <sys/sysctl.h>
#import <notify.h>
#import <fcntl.h>
#import <unistd.h>
#import <math.h>
#import "Capability.h"

static NSUInteger AQSequence;
static dispatch_queue_t AQQueue;
static BOOL AQPreferencesPending;
#ifdef AQ_DIAGNOSTICS_TEST
static void (^AQTestLogHandler)(NSDictionary *);
#endif

static void AQLog(NSString *event, NSDictionary *fields) {
    NSMutableDictionary *record = [fields mutableCopy];
    record[@"event"] = event;
    @synchronized (NSProcessInfo.class) { record[@"seq"] = @(++AQSequence); }
#ifdef AQ_DIAGNOSTICS_TEST
    if (AQTestLogHandler) { AQTestLogHandler(record); return; }
#endif
    NSData *json = [NSJSONSerialization dataWithJSONObject:record options:NSJSONWritingSortedKeys error:nil];
    if (json) NSLog(@"AirQuickDiagnostics: %@", [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]);
}

static NSString *AQToken(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 128) return @"unavailable";
    NSCharacterSet *invalid = [[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.,:+~-$"] invertedSet];
    return [value rangeOfCharacterFromSet:invalid].location == NSNotFound ? value : @"unavailable";
}

static NSDictionary *AQPackage(NSString *status, NSString *identifier) {
    for (NSString *entry in [status componentsSeparatedByString:@"\n\n"]) {
        NSMutableDictionary *fields = [NSMutableDictionary dictionary];
        for (NSString *line in [entry componentsSeparatedByString:@"\n"]) {
            NSRange colon = [line rangeOfString:@": "];
            if (colon.location == NSNotFound) continue;
            fields[[line substringToIndex:colon.location]] = [line substringFromIndex:colon.location + 2];
        }
        if (![fields[@"Package"] isEqual:identifier]) continue;
        return @{@"id": identifier, @"present": @YES,
                 @"installed": @([fields[@"Status"] isEqual:@"install ok installed"]),
                 @"version": AQToken(fields[@"Version"]), @"architecture": AQToken(fields[@"Architecture"])};
    }
    return @{@"id": identifier, @"present": @NO, @"installed": @NO};
}

static NSString *AQSHA256(NSString *path) {
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return @"unavailable";
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    unsigned char buffer[32768];
    ssize_t count;
    while ((count = read(fd, buffer, sizeof(buffer))) > 0) CC_SHA256_Update(&context, buffer, (CC_LONG)count);
    close(fd);
    if (count < 0) return @"unavailable";
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *result = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(digest); ++i) [result appendFormat:@"%02x", digest[i]];
    return result;
}

static NSString *AQOwner(const void *address) {
    Dl_info info = {0};
    if (address && dladdr(address, &info) && info.dli_fname) return AQToken(@(info.dli_fname).lastPathComponent);
    return @"unavailable";
}

static NSDictionary *AQMethod(NSString *className, NSString *selectorName) {
    Class cls = NSClassFromString(className);
    Method method = cls ? class_getInstanceMethod(cls, NSSelectorFromString(selectorName)) : NULL;
    NSMutableDictionary *result = [@{@"class": className, @"selector": selectorName, @"present": @((BOOL)(method != NULL))} mutableCopy];
    if (method) {
        result[@"encoding"] = @(method_getTypeEncoding(method) ?: "");
        result[@"arguments"] = @(method_getNumberOfArguments(method));
        result[@"owner"] = AQOwner((const void *)method_getImplementation(method));
    }
    return result;
}

static void AQImages(void) {
    static NSMutableDictionary *hashes;
    if (!hashes) hashes = [NSMutableDictionary dictionary];
    for (NSString *name in @[@"AirQuick.dylib", @"AirQuickCore"]) {
        NSString *loadedPath = nil;
        for (uint32_t index = 0; index < _dyld_image_count(); ++index) {
            const char *raw = _dyld_get_image_name(index);
            if (raw && [@(raw).lastPathComponent isEqual:name]) { loadedPath = @(raw); break; }
        }
        NSString *relative = [name isEqual:@"AirQuick.dylib"] ? @"Library/MobileSubstrate/DynamicLibraries/AirQuick.dylib" : @"Library/Frameworks/AirQuickCore.framework/AirQuickCore";
        NSString *root = [NSFileManager.defaultManager fileExistsAtPath:@"/var/jb"] ? @"/var/jb" : @"/";
        NSString *path = loadedPath ?: [root stringByAppendingPathComponent:relative];
        NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
        NSString *key = [NSString stringWithFormat:@"%@:%@:%@", path, attributes[NSFileSize], attributes[NSFileModificationDate]];
        NSDictionary *cached = hashes[name];
        NSString *hash = [cached[@"key"] isEqual:key] && ![cached[@"sha256"] isEqual:@"unavailable"] ? cached[@"sha256"] : AQSHA256(path);
        hashes[name] = @{@"key": key, @"sha256": hash};
        // The hash describes the file on disk, not a live process memory dump.
        AQLog(@"image", @{@"name": name, @"loaded": @((BOOL)(loadedPath != nil)), @"statSucceeded": @((BOOL)(attributes != nil)), @"sha256": hash, @"hashSource": @"disk"});
    }
}

static NSDictionary *AQMode(id mode, BOOL synchronized, double elapsed) {
    return @{@"type": mode ? ([mode isKindOfClass:NSString.class] ? @"NSString" : NSStringFromClass([mode class])) : @"missing",
             @"value": !mode ? @"missing" : ([mode isKindOfClass:NSString.class] && [mode isEqual:@"Everyone"] ? @"Everyone" : @"other"),
             @"synchronized": @(synchronized), @"elapsedMs": @((NSUInteger)MAX(0, elapsed)), @"bridgePresent": @((BOOL)(NSClassFromString(@"AQNearbyBridge") != Nil))};
}

static void AQReadPreferences(void) {
    if (AQPreferencesPending) { AQLog(@"snapshot_error", @{@"reason": @"preferences_pending"}); return; }
    AQPreferencesPending = YES;
    __block BOOL finished = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), AQQueue, ^{
        if (!finished) AQLog(@"snapshot_error", @{@"reason": @"preferences_timeout"});
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            double started = NSProcessInfo.processInfo.systemUptime;
            BOOL synced = CFPreferencesAppSynchronize(CFSTR("com.apple.sharingd"));
            id mode = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("DiscoverableMode"), CFSTR("com.apple.sharingd")));
            NSDictionary *record = AQMode(mode, synced, (NSProcessInfo.processInfo.systemUptime - started) * 1000);
            dispatch_async(AQQueue, ^{ finished = YES; AQPreferencesPending = NO; AQLog(@"mode", record); });
        }
    });
}

// Public UIKit getters only, without linking UIKit into sharingd or loading views.
static id AQGetter(id object, NSString *name) {
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *signature = [object methodSignatureForSelector:selector];
    if (![object respondsToSelector:selector] || signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.selector = selector;
    [invocation invokeWithTarget:object];
    __unsafe_unretained id value = nil;
    [invocation getReturnValue:&value];
    return value;
}

static void AQUI(NSString *phase) {
    if (![NSProcessInfo.processInfo.processName isEqual:@"AirDrop"]) return;
    id app = AQGetter(NSClassFromString(@"UIApplication"), @"sharedApplication");
    id scenes = AQGetter(app, @"connectedScenes");
    NSMutableArray *pending = [NSMutableArray array];
    NSMutableArray *allWindows = [NSMutableArray array];
    if ([scenes isKindOfClass:NSSet.class]) for (id scene in scenes) {
        id windows = AQGetter(scene, @"windows");
        if ([windows isKindOfClass:NSArray.class]) [allWindows addObjectsFromArray:windows];
    }
    if (!allWindows.count) {
        id windows = AQGetter(app, @"windows");
        if ([windows isKindOfClass:NSArray.class]) [allWindows addObjectsFromArray:windows];
    }
    for (id window in allWindows) {
        id root = AQGetter(window, @"rootViewController");
        if (root) [pending addObject:root];
    }
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSUInteger count = 0;
    while (pending.count && count++ < 32) {
        id controller = pending.lastObject; [pending removeLastObject];
        if ([seen containsObject:controller]) continue;
        [seen addObject:controller];
        id nav = AQGetter(controller, @"navigationController");
        NSString *request = @"airDropViewServiceRequestingSharedItemsWithDataRequest:completionHandler:";
        Method method = nav ? class_getInstanceMethod([nav class], NSSelectorFromString(request)) : NULL;
        AQLog(@"ui", @{@"phase": phase, @"class": NSStringFromClass([controller class]), @"navigationClass": nav ? NSStringFromClass([nav class]) : @"none",
                      @"requestSelector": @((BOOL)(method != NULL)), @"encoding": method ? @(method_getTypeEncoding(method)) : @"missing", @"main": @(NSThread.isMainThread)});
        id presented = AQGetter(controller, @"presentedViewController");
        if (presented) [pending addObject:presented];
        id children = AQGetter(controller, @"childViewControllers");
        if ([children isKindOfClass:NSArray.class]) [pending addObjectsFromArray:children];
    }
    if (!count) AQLog(@"ui", @{@"phase": phase, @"class": @"none", @"navigationClass": @"none", @"requestSelector": @NO, @"encoding": @"missing", @"main": @YES});
}

// Tokens are process-local, bounded and never contain the original transfer ID.
static NSMutableDictionary<NSString *, NSDictionary *> *AQTransferTokens;
static NSUInteger AQTransferCounter;
static NSDictionary *AQTransferAtTime(NSDictionary *event, NSTimeInterval now) {
    NSArray *states = @[@"connecting", @"waiting", @"sending", @"receiving", @"awaitingConsent", @"awaiting_consent", @"awaitingAcceptance", @"transferring", @"complete", @"completed", @"failed", @"cancelled", @"consent", @"finished", @"rejected"];
    id direction = event[@"direction"], state = event[@"state"], identifier = event[@"id"];
    NSMutableDictionary *record = [@{@"direction": [@[@"incoming", @"outgoing"] containsObject:direction ?: NSNull.null] ? direction : @"other",
        @"state": [states containsObject:state ?: NSNull.null] ? state : @"other"} mutableCopy];
    id progress = event[@"progress"];
    if ([progress isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)progress) != CFBooleanGetTypeID()) {
        double fraction = [progress doubleValue];
        if (isfinite(fraction) && fraction >= 0 && fraction <= 1) record[@"progressPermille"] = @((NSUInteger)(fraction * 1000));
    }
    if (![identifier isKindOfClass:NSString.class] || ![identifier length] || [identifier length] > 256) return record;
    @synchronized (NSProcessInfo.class) {
        if (!AQTransferTokens) AQTransferTokens = [NSMutableDictionary dictionary];
        for (NSString *key in [AQTransferTokens allKeys]) {
            if (now - [AQTransferTokens[key][@"time"] doubleValue] >= 600) [AQTransferTokens removeObjectForKey:key];
        }
        NSDictionary *previous = AQTransferTokens[identifier];
        BOOL beginning = [@[@"connecting", @"consent"] containsObject:state ?: NSNull.null];
        if (beginning && [previous[@"terminal"] boolValue]) { [AQTransferTokens removeObjectForKey:identifier]; previous = nil; }
        if (!previous && AQTransferTokens.count >= 128) {
            NSString *oldest = nil;
            for (NSString *key in AQTransferTokens) {
                NSDictionary *item = AQTransferTokens[key];
                if ([item[@"terminal"] boolValue] && (!oldest || [item[@"time"] doubleValue] < [AQTransferTokens[oldest][@"time"] doubleValue])) oldest = key;
            }
            if (oldest) [AQTransferTokens removeObjectForKey:oldest];
            else return record;
        }
        if (!previous && AQTransferCounter >= 999999999) return record;
        NSString *token = previous[@"token"] ?: [NSString stringWithFormat:@"t%lu", (unsigned long)++AQTransferCounter];
        BOOL terminal = [@[@"complete", @"completed", @"failed", @"cancelled", @"finished", @"rejected"] containsObject:state ?: NSNull.null];
        AQTransferTokens[identifier] = @{@"token": token, @"time": @(now), @"terminal": @(terminal)};
        record[@"localToken"] = token;
    }
    return record;
}
static NSDictionary *AQTransfer(NSDictionary *event) {
    return AQTransferAtTime(event, NSProcessInfo.processInfo.systemUptime);
}

static NSDictionary *AQEnvironment(void) {
    struct utsname machine = {0}; uname(&machine);
    char build[128] = {0}; size_t size = sizeof(build); sysctlbyname("kern.osversion", build, &size, NULL, 0);
#if defined(__arm64e__)
    NSString *arch = @"arm64e";
#else
    NSString *arch = @"arm64";
#endif
    NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
    NSString *version = [NSString stringWithFormat:@"%ld.%ld.%ld", (long)os.majorVersion, (long)os.minorVersion, (long)os.patchVersion];
    return @{@"model": AQToken(@(machine.machine)), @"os": version,
                           @"build": AQToken(@(build)), @"arch": arch, @"rootlessLayoutPresent": @([NSFileManager.defaultManager fileExistsAtPath:@"/var/jb"]), @"version": @"0.2.5"};
}

// Static capability observations, not proof of an installer return branch.
static void AQRuntimeSnapshot(NSString *phase) {
    @autoreleasepool {
        @try {
            NSArray *frameworks = @[@"ClassroomKit", @"ClassKit", @"Sharing", @"Network", @"Combine", @"UIKitCore"];
            NSMutableSet *loaded = [NSMutableSet set];
            for (uint32_t index = 0; index < _dyld_image_count(); ++index) {
                const char *raw = _dyld_get_image_name(index);
                NSString *name = raw ? @(raw).lastPathComponent : nil;
                if (name && [frameworks containsObject:name]) [loaded addObject:name];
            }
            for (NSString *name in frameworks) AQLog(@"framework", @{@"phase": phase, @"name": name, @"loaded": @([loaded containsObject:name])});
            for (NSDictionary *record in AQDiagnosticCapabilities(phase)) AQLog(@"capability", record);
            NSDictionary *checks = @{
                @"AQNearbyBridge": @[@"startReceiving", @"stopReceiving", @"startDiscovery", @"stopDiscovery"],
                @"SDShareSheetAirDropTransferUpdate": @[],
                @"SDShareSheetSession": @[],
                @"SDShareSheetAirDropController": @[@"send:to:itemPreviewData:requestSource:"],
                @"SFAirDropBrowser": @[@"start", @"stop", @"updateDiscoveredPeople"],
                @"SFAirDropNode": @[@"startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:", @"cancelSend"],
                @"SDAirDropClassroomTransferManager": @[@"init", @"activate", @"dispatchQueue", @"alertManager:acceptingTransferWithRecordID:withDestinationURL:shouldExtractMediaFromPhotosBundlesForRecordID:", @"alertManager:cancelingTransferWithRecordID:withFailureReason:", @"updateTransferWithIdentifier:withState:information:completionHandler:"],
                @"SDAirDropReceiveManager": @[@"alertManager:acceptingTransferWithRecordID:withDestinationURL:shouldExtractMediaFromPhotosBundlesForRecordID:", @"alertManager:cancelingTransferWithRecordID:withFailureReason:"],
                @"CRKConcreteSharingAirDropTransfer": @[@"initWithAutoAccept:hideProgress:senderName:previewImageData:bundleID:sourceBundleID:itemsDescription:fileURLs:resultHandler:", @"identifier", @"manager", @"transferInfoDictionary", @"invalidate"],
                @"UIViewController": @[@"viewDidAppear:", @"viewDidDisappear:"]
            };
            for (NSString *name in [[checks allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
                Class cls = NSClassFromString(name);
                const char *image = cls ? class_getImageName(cls) : NULL;
                AQLog(@"class", @{@"phase": phase, @"name": name, @"present": @((BOOL)(cls != Nil)), @"owner": image ? AQToken(@(image).lastPathComponent) : @"unavailable"});
                for (NSString *selector in checks[name]) {
                    NSMutableDictionary *record = [AQMethod(name, selector) mutableCopy]; record[@"phase"] = phase;
                    AQLog(@"method", record);
                }
            }
            Class browser = NSClassFromString(@"SFAirDropBrowser");
            Ivar people = browser ? class_getInstanceVariable(browser, "_people") : NULL;
            AQLog(@"method", @{@"phase": phase, @"class": @"SFAirDropBrowser", @"selector": @"_people", @"present": @((BOOL)(people != NULL)), @"encoding": people ? @(ivar_getTypeEncoding(people)) : @"missing"});
            NSArray *symbols = [@[@"$s7Combine18PassthroughSubjectC4sendyyxF"] arrayByAddingObjectsFromArray:AQDiagnosticNetworkSymbols()];
            for (NSString *name in symbols) {
                void *entry = dlsym(RTLD_DEFAULT, name.UTF8String);
                AQLog(@"symbol", @{@"phase": phase, @"name": name, @"present": @((BOOL)(entry != NULL)), @"owner": AQOwner(entry)});
            }
        } @catch (__unused NSException *exception) {
            AQLog(@"snapshot_error", @{@"reason": @"exception"});
        }
    }
}

static void AQSnapshot(void) {
    @autoreleasepool {
        static double lastSnapshot;
        double now = NSProcessInfo.processInfo.systemUptime;
        if (now - lastSnapshot < 1) return;
        lastSnapshot = now;
        AQLog(@"heartbeat", @{});
        AQLog(@"environment", AQEnvironment());
        NSString *status = nil;
        BOOL rootless = [NSFileManager.defaultManager fileExistsAtPath:@"/var/jb"];
        NSArray *statusPaths = rootless ? @[@"/var/jb/Library/dpkg/status", @"/var/jb/var/lib/dpkg/status"] : @[@"/Library/dpkg/status", @"/var/lib/dpkg/status"];
        for (NSString *path in statusPaths) {
            status = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
            if (status.length) break;
        }
        if (status.length) for (NSString *identifier in @[@"com.yyyywaiwai.airquick", @"dev.airquick", @"com.yyyywaiwai.airquick.diagnostics"]) AQLog(@"package", AQPackage(status, identifier));
        else AQLog(@"snapshot_error", @{@"reason": @"package_status_unreadable"});
        AQImages();
        AQRuntimeSnapshot(@"periodic");
        AQReadPreferences();
        dispatch_async(dispatch_get_main_queue(), ^{ AQUI(@"periodic"); });
    }
}

static void AQObserveTransfer(NSNotification *note) {
    NSDictionary *record = AQTransfer(note.userInfo ?: @{});
    AQLog(@"transfer", record);
    if ([record[@"direction"] isEqual:@"incoming"] && [record[@"state"] isEqual:@"consent"]) {
        dispatch_async(AQQueue, ^{ AQRuntimeSnapshot(@"consent"); });
    }
}

static BOOL AQSnapshotRequestDue(NSTimeInterval now) {
    static NSTimeInterval last = -1;
    if (last >= 0 && now - last < 1) return NO;
    last = now;
    return YES;
}

#ifndef AQ_DIAGNOSTICS_TEST
%ctor {
    @autoreleasepool {
        NSString *process = NSProcessInfo.processInfo.processName;
        if (![@[@"AirDrop", @"sharingd"] containsObject:process]) return;
        AQQueue = dispatch_queue_create("com.yyyywaiwai.airquick.diagnostics", DISPATCH_QUEUE_SERIAL);
        static dispatch_source_t timer;
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, AQQueue);
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), 15 * NSEC_PER_SEC, NSEC_PER_SEC);
        dispatch_source_set_event_handler(timer, ^{ AQSnapshot(); });
        dispatch_resume(timer);
        static int token;
        notify_register_dispatch("com.yyyywaiwai.airquick.diagnostics.snapshot", &token, AQQueue, ^(int value) {
            (void)value;
            if (!AQSnapshotRequestDue(NSProcessInfo.processInfo.systemUptime)) return;
            AQLog(@"environment", AQEnvironment());
            AQRuntimeSnapshot(@"initial");
            AQSnapshot();
        });
        NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
        [center addObserverForName:@"AQDevicesChanged" object:nil queue:nil usingBlock:^(NSNotification *note) {
            id devices = note.userInfo[@"devices"];
            AQLog(@"devices", @{@"count": @([devices isKindOfClass:NSArray.class] ? [devices count] : 0)});
        }];
        [center addObserverForName:@"AQTransferChanged" object:nil queue:nil usingBlock:^(NSNotification *note) { AQObserveTransfer(note); }];
        dispatch_async(AQQueue, ^{
            AQLog(@"environment", AQEnvironment());
            AQRuntimeSnapshot(@"initial");
            dispatch_async(dispatch_get_main_queue(), ^{ AQUI(@"initial"); });
        });
    }
}
#endif
