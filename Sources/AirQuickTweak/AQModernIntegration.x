#import "AQModernDiscovery.h"
#import "AQModernSelection.h"
#import "AQModernDecoration.h"
#import "AQModernProviderFiles.h"
#import "AQSubjectSelection.h"
#import <math.h>
#import <objc/runtime.h>

#ifndef AQ_MODERN_INTEGRATION
#define AQ_MODERN_INTEGRATION 0
#endif

#if AQ_MODERN_INTEGRATION
#import "AQHookSignature.h"

@interface AQModernViewController : NSObject
- (void)viewDidAppear:(BOOL)animated;
- (void)viewDidDisappear:(BOOL)animated;
@property(nonatomic, readonly) NSArray *childViewControllers;
@property(nonatomic, readonly) id parentViewController;
@property(nonatomic, readonly) id navigationController;
@property(nonatomic, readonly) id view;
@property(nonatomic, readonly) id topViewController;
@property(nonatomic, readonly) BOOL isBeingDismissed;
@property(nonatomic, readonly) BOOL isMovingFromParentViewController;
@end
@interface AQModernView : NSObject
@property(nonatomic, readonly) id window;
@end

static id AQModernPicker(id controller) {
    if (!NSThread.isMainThread || ![controller respondsToSelector:@selector(navigationController)]) return nil;
    id nav = [(AQModernViewController *)controller navigationController];
    SEL request = @selector(airDropViewServiceRequestingSharedItemsWithDataRequest:completionHandler:);
    NSMethodSignature *signature = [nav methodSignatureForSelector:request];
    if (![nav respondsToSelector:@selector(topViewController)] || [(AQModernViewController *)nav topViewController] != controller ||
        !signature || signature.numberOfArguments != 4 || strcmp(signature.methodReturnType, @encode(void)) ||
        [signature getArgumentTypeAtIndex:2][0] != '@' || [signature getArgumentTypeAtIndex:2][1] == '?' ||
        strcmp([signature getArgumentTypeAtIndex:3], "@?")) return nil;
    return controller;
}

@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
- (void)sendToDevice:(NSString *)device urls:(NSArray<NSURL *> *)urls identifier:(NSString *)identifier;
- (void)sendToDevice:(NSString *)device text:(NSString *)text identifier:(NSString *)identifier;
- (BOOL)cancelOutgoingTransfer:(NSString *)identifier;
@end

@class AQModernTransfer;
@interface AQModernSession : NSObject
@property(nonatomic, weak) id controller;
@property(nonatomic, weak) id picker;
@property(nonatomic) BOOL visible;
@property(nonatomic) NSUInteger generation;
@property(nonatomic, strong) NSMutableDictionary<NSUUID *, AQModernTransfer *> *transfers;
@property(nonatomic, copy) NSArray<NSItemProvider *> *providers;
@property(nonatomic) BOOL requestPending;
@property(nonatomic) NSUInteger requestSerial;
@end
@implementation AQModernSession
@end
@interface AQModernTransfer : NSObject
@property(nonatomic, strong) AQModernSession *session;
@property(nonatomic, copy) NSUUID *uuid;
@property(nonatomic, copy) NSString *device;
@property(nonatomic, copy) NSString *identifier;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) BOOL started;
@property(nonatomic) BOOL terminal;
@property(nonatomic, strong) AQModernProviderFiles *loader;
@end
@implementation AQModernTransfer
@end

static NSMapTable<id, AQModernSession *> *AQModernSessions;
static NSMutableDictionary<NSString *, AQModernTransfer *> *AQModernTransfers;
static BOOL AQModernEnabled;
static BOOL AQModernWatching;

static BOOL AQRender(id picker, NSUUID *uuid, AQModernDecorationState state, double progress, NSString *failure, NSString *debug) {
    if (AQModernRenderDecoration(picker, uuid, state, progress, failure, debug)) return YES;
    // shortcut: retain status text on unverified native UI ABIs until their adapters are validated.
    NSString *label = state == AQModernDecorationPreparing ? @"準備中" : state == AQModernDecorationWaiting ? @"確認待ち" :
        state == AQModernDecorationSending ? [NSString stringWithFormat:@"送信中 %.0f%%", fmax(0, fmin(1, progress)) * 100] :
        state == AQModernDecorationSent ? @"送信済み" : state == AQModernDecorationCancelled ? @"キャンセル済み" : @"転送失敗";
    return AQModernDiscoverySetStatus(uuid, label);
}

static BOOL AQModernLive(AQModernSession *session) {
    id controller = session.controller, picker = session.picker;
    return NSThread.isMainThread && session.visible && controller && picker &&
        AQModernPicker(controller) == picker && [(AQModernView *)[(AQModernViewController *)controller view] window] != nil;
}

static void AQModernRefreshReadiness(void) {
    BOOL ready = NO;
    for (AQModernSession *session in AQModernSessions.objectEnumerator.allObjects)
        if (AQModernLive(session)) ready = YES;
    AQModernDiscoverySetSelectionReady(AQModernEnabled && ready);
}

static BOOL AQModernCurrent(AQModernTransfer *transfer) {
    return transfer && !transfer.terminal && AQModernTransfers[transfer.identifier] == transfer &&
        transfer.session.transfers[transfer.uuid] == transfer && transfer.generation == transfer.session.generation;
}

static void AQModernEnd(AQModernTransfer *transfer, AQModernDecorationState state, NSString *message, BOOL cancel) {
    if (!transfer || transfer.terminal) return;
    if (message) NSLog(@"AirQuick: modern terminal reason=%@", message);
    transfer.terminal = YES;
    AQModernSession *session = transfer.session;
    if (AQModernTransfers[transfer.identifier] == transfer) [AQModernTransfers removeObjectForKey:transfer.identifier];
    if (session.transfers[transfer.uuid] == transfer) [session.transfers removeObjectForKey:transfer.uuid];
    if (cancel && transfer.started) [AQNearbyBridge.shared cancelOutgoingTransfer:transfer.identifier];
    if (AQModernLive(session) && !AQRender(session.picker, transfer.uuid, state, 1, message, nil)) {
        session.visible = NO;
        NSLog(@"AirQuick: modern terminal decoration failed");
    }
    if (state == AQModernDecorationSent && AQModernLive(session)) {
        // Quick Share may stop advertising immediately; allow the stock Sent state to render.
        NSString *device = transfer.device, *identifier = transfer.identifier;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            AQModernDiscoverySetPIN(device, identifier, nil);
        });
    } else AQModernDiscoverySetPIN(transfer.device, transfer.identifier, nil);
    [transfer.loader cleanup];
    transfer.loader = nil;
    transfer.session = nil;
    AQModernRefreshReadiness();
    NSLog(@"AirQuick: modern terminal state=%lu cancelled=%d", (unsigned long)state, cancel);
}

static void AQModernCancelSession(AQModernSession *session) {
    session.providers = nil; session.requestPending = NO; session.requestSerial++;
    for (AQModernTransfer *transfer in [session.transfers.allValues copy])
        AQModernEnd(transfer, AQModernDecorationCancelled, nil, YES);
    AQModernClearDecorations(session.controller);
}

static void AQModernWatchDetached(void) {
    if (AQModernWatching || !AQModernTransfers.count) return;
    AQModernWatching = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        AQModernWatching = NO;
        for (AQModernTransfer *transfer in [AQModernTransfers.allValues copy])
            if (AQModernCurrent(transfer) && !AQModernLive(transfer.session)) AQModernCancelSession(transfer.session);
        AQModernWatchDetached();
    });
}

static void AQModernStartProviders(AQModernTransfer *transfer, NSArray<NSItemProvider *> *providers) {
    if (!AQModernCurrent(transfer) || transfer.loader || transfer.started) return;
    if (!AQModernLive(transfer.session)) { AQModernCancelSession(transfer.session); return; }
    __weak AQModernTransfer *weakTransfer = transfer;
    transfer.loader = [[AQModernProviderFiles alloc] initWithProviders:providers completion:^(NSArray<NSURL *> *urls, NSString *text, NSError *error) {
        AQModernTransfer *ready = weakTransfer;
        if (!AQModernCurrent(ready)) return;
        if (!AQModernLive(ready.session)) { AQModernCancelSession(ready.session); return; }
        BOOL validURLs = [urls isKindOfClass:NSArray.class] && urls.count > 0 && text == nil;
        if (validURLs) for (id value in urls) if (![value isKindOfClass:NSURL.class]) { validURLs = NO; break; }
        BOOL validText = [text isKindOfClass:NSString.class] && text.length > 0 && urls == nil;
        NSString *available = nil;
        if (error || !(validURLs || validText) || !AQModernLookupUUID(ready.uuid, &available) || ![available isEqual:ready.device]) {
            AQModernEnd(ready, AQModernDecorationFailed, @"共有項目の読み込みに失敗しました", NO);
            return;
        }
        ready.started = YES;
        NSLog(@"AirQuick: modern send start items=%lu text=%d", (unsigned long)(validURLs ? urls.count : 1), validText);
        if (validText) [AQNearbyBridge.shared sendToDevice:ready.device text:text identifier:ready.identifier];
        else [AQNearbyBridge.shared sendToDevice:ready.device urls:urls identifier:ready.identifier];
    }];
    [transfer.loader start];
}

static void AQModernRequestProviders(AQModernSession *session, id controller) {
    if (session.requestPending) return;
    NSLog(@"AirQuick: modern item request start");
    session.requestPending = YES;
    NSUInteger serial = ++session.requestSerial, generation = session.generation;
    __weak AQModernSession *weakSession = session;
    void (^finish)(id, NSString *) = ^(id itemData, NSString *failure) {
        AQModernSession *live = weakSession;
        if (!live || !live.requestPending || live.requestSerial != serial || live.generation != generation) return;
        live.requestPending = NO;
        if (!AQModernLive(live)) { AQModernCancelSession(live); return; }
        NSArray<NSItemProvider *> *providers = failure ? nil : AQModernProvidersFromItemData(itemData);
        NSLog(@"AirQuick: modern item providers=%lu", (unsigned long)providers.count);
        if (providers.count) live.providers = providers;
        for (AQModernTransfer *waiting in [live.transfers.allValues copy]) {
            if (waiting.loader || waiting.started) continue;
            if (providers.count) AQModernStartProviders(waiting, providers);
            else AQModernEnd(waiting, AQModernDecorationFailed, failure ?: @"共有項目の取得に失敗しました", NO);
        }
    };
    if (!AQModernRequestItemData(controller, ^(id itemData) { finish(itemData, nil); })) {
        finish(nil, @"共有項目の要求に失敗しました"); return;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        finish(nil, @"共有項目の取得がタイムアウトしました");
    });
}

static void AQModernSelect(NSUUID *uuid, NSString *device, id controller) {
    if (!NSThread.isMainThread) {
        NSLog(@"AirQuick: modern selection was not on main; discarded");
        return;
    }
    AQModernSession *session = [AQModernSessions objectForKey:controller];
    if (!AQModernEnabled || !AQModernLive(session)) return;
    AQModernTransfer *active = session.transfers[uuid];
    if (active) { AQModernEnd(active, AQModernDecorationCancelled, nil, YES); return; }
    NSString *currentDevice = nil;
    if (!device || !AQModernLookupUUID(uuid, &currentDevice) || ![device isEqual:currentDevice]) {
        AQRender(session.picker, uuid, AQModernDecorationFailed, 0, @"相手機器が見つかりません", nil);
        return;
    }
    AQModernTransfer *transfer = [AQModernTransfer new];
    transfer.session = session; transfer.uuid = uuid; transfer.device = device;
    transfer.identifier = NSUUID.UUID.UUIDString; transfer.generation = session.generation;
    if (!AQModernDiscoveryReserve(device, uuid, transfer.identifier)) {
        AQRender(session.picker, uuid, AQModernDecorationFailed, 0, @"相手機器は別の転送で使用中です", nil);
        return;
    }
    session.transfers[uuid] = transfer; AQModernTransfers[transfer.identifier] = transfer;
    AQModernWatchDetached();
    if (!AQRender(session.picker, uuid, AQModernDecorationPreparing, 0, nil, nil)) {
        AQModernEnd(transfer, AQModernDecorationFailed, @"共有画面の準備に失敗しました", NO);
        return;
    }
    if (session.providers.count) AQModernStartProviders(transfer, session.providers);
    else AQModernRequestProviders(session, controller);
}

static void AQModernTransferEvent(NSDictionary *event) {
    if (![event[@"direction"] isEqual:@"outgoing"] || ![event[@"id"] isKindOfClass:NSString.class] ||
        ![event[@"state"] isKindOfClass:NSString.class]) return;
    AQModernTransfer *transfer = AQModernTransfers[event[@"id"]];
    if (!AQModernCurrent(transfer) || !transfer.started) return;
    if (!AQModernLive(transfer.session)) { AQModernEnd(transfer, AQModernDecorationCancelled, nil, YES); return; }
    NSString *state = event[@"state"];
    if (![state isEqual:@"sending"]) NSLog(@"AirQuick: modern transfer event=%@", state);
    if ([state isEqual:@"waiting"]) {
        NSString *pin = event[@"pin"];
        if (![pin isKindOfClass:NSString.class] || pin.length != 4) {
            AQModernEnd(transfer, AQModernDecorationFailed, @"確認コードの取得に失敗しました", YES); return;
        }
        if (!AQRender(transfer.session.picker, transfer.uuid, AQModernDecorationWaiting, 0, nil, nil) ||
            !AQModernDiscoverySetPIN(transfer.device, transfer.identifier, pin))
            AQModernEnd(transfer, AQModernDecorationFailed, @"確認コードの表示に失敗しました", YES);
    } else if ([state isEqual:@"sending"]) {
        id value = event[@"progress"];
        double progress = [value isKindOfClass:NSNumber.class] ? [value doubleValue] : 0;
        if (!isfinite(progress) || !AQRender(transfer.session.picker, transfer.uuid, AQModernDecorationSending, fmax(0, fmin(1, progress)), nil, nil))
            AQModernEnd(transfer, AQModernDecorationFailed, @"進捗表示の更新に失敗しました", YES);
    } else if ([state isEqual:@"finished"]) AQModernEnd(transfer, AQModernDecorationSent, nil, NO);
    else if ([state isEqual:@"failed"]) {
        AQModernEnd(transfer, AQModernDecorationFailed, @"転送に失敗しました", NO);
    }
    else if ([state isEqual:@"cancelled"]) AQModernEnd(transfer, AQModernDecorationCancelled, nil, NO);
}

FOUNDATION_EXPORT __attribute__((visibility("default"), used)) void AQModernCancelNative18(void *controller, void *uuid) {
    if (!NSThread.isMainThread) return;
    id object = (__bridge id)controller, endpoint = (__bridge id)uuid;
    if (![endpoint isKindOfClass:NSUUID.class]) return;
    AQModernSession *session = [AQModernSessions objectForKey:object];
    AQModernTransfer *transfer = session.transfers[endpoint];
    if (AQModernLive(session) && AQModernCurrent(transfer))
        AQModernEnd(transfer, AQModernDecorationCancelled, nil, YES);
}

static void AQModernDidAppear(id controller) {
    if (!NSThread.isMainThread) { NSLog(@"AirQuick: modern appearance was not on main"); return; }
    id picker = AQModernPicker(controller);
    if (!picker) return;
    id navigation = [(AQModernViewController *)controller navigationController];
    id window = [(AQModernView *)[(AQModernViewController *)controller view] window];
    BOOL itemRequest = [navigation respondsToSelector:@selector(airDropViewServiceRequestingSharedItemsWithDataRequest:completionHandler:)];
    if (!AQModernEnabled || !window || !itemRequest || !AQModernInstallItemRequestObservation([navigation class])) return;
    AQModernSession *session = [AQModernSessions objectForKey:controller];
    if (!session) {
        session = [AQModernSession new]; session.controller = controller;
        session.transfers = [NSMutableDictionary dictionary];
        [AQModernSessions setObject:session forKey:controller];
    } else AQModernCancelSession(session);
    session.picker = picker; session.visible = YES; session.generation++;
    AQModernItemCacheBegin(navigation);
    AQModernRefreshReadiness();
}

static void AQModernDidDisappear(id controller) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            AQModernSession *detached = [AQModernSessions objectForKey:controller];
            if (detached && ![(AQModernView *)[(AQModernViewController *)controller view] window]) {
                detached.visible = NO; AQModernCancelSession(detached);
                AQModernItemCacheEnd([(AQModernViewController *)controller navigationController]);
                AQModernRefreshReadiness();
            }
        });
        return;
    }
    AQModernSession *session = [AQModernSessions objectForKey:controller];
    if (!session) return;
    session.visible = NO;
    // The sender is scoped to this stock sheet; hiding it cancels only its QS transfers.
    AQModernCancelSession(session);
    AQModernItemCacheEnd([(AQModernViewController *)controller navigationController]);
    AQModernRefreshReadiness();
    NSLog(@"AirQuick: modern disappearing main=%d dismissing=%d moving=%d parent=%d",
          NSThread.isMainThread, [(AQModernViewController *)controller isBeingDismissed],
          [(AQModernViewController *)controller isMovingFromParentViewController],
          [(AQModernViewController *)controller parentViewController] != nil);
}

%group AQModernLifecycle
%hook AQModernViewController
- (void)viewDidAppear:(BOOL)animated {
    if (!&%orig) return;
    %orig;
    AQModernDidAppear(self);
}
static BOOL AQModernAppearanceHookReady(void) { return &%orig != NULL; }

- (void)viewDidDisappear:(BOOL)animated {
    if (!&%orig) return;
    if (!NSThread.isMainThread) {
        %orig;
        AQModernDidDisappear(self);
        return;
    }
    AQModernDidDisappear(self);
    %orig;
}
static BOOL AQModernDisappearanceHookReady(void) { return &%orig != NULL; }
%end
%end

static void AQPortableRoute(NSUUID *uuid) {
    NSString *device = nil;
    if (!AQModernLookupUUID(uuid, &device)) return;
    AQModernSession *only = nil;
    for (AQModernSession *candidate in AQModernSessions.objectEnumerator.allObjects) {
        if (!AQModernLive(candidate)) continue;
        if (only) return; // Never choose shared data from an ambiguous sheet.
        only = candidate;
    }
    if (only) AQModernSelect(uuid, device, only.controller);
}
static BOOL AQInstallPortableUI(void) {
    Class viewController = NSClassFromString(@"UIViewController");
    const char *arguments[] = {@encode(BOOL)};
    if (!AQMethodMatches(viewController, @selector(viewDidAppear:), arguments, 1) ||
        !AQMethodMatches(viewController, @selector(viewDidDisappear:), arguments, 1)) return NO;
    if (!AQInstallSubjectSelection(^BOOL(NSUUID *uuid) {
        if (!AQModernLookupUUID(uuid, NULL)) return NO;
        if (NSThread.isMainThread) AQPortableRoute(uuid);
        else dispatch_async(dispatch_get_main_queue(), ^{ AQPortableRoute(uuid); });
        return YES;
    })) return NO;
    if (!AQInstallModernDiscovery()) return NO;
    AQModernSessions = [NSMapTable weakToStrongObjectsMapTable];
    AQModernTransfers = [NSMutableDictionary dictionary];
    [[NSNotificationCenter defaultCenter] addObserverForName:@"AQTransferChanged" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
        if (note.object == AQNearbyBridge.shared && [note.userInfo isKindOfClass:NSDictionary.class]) AQModernTransferEvent(note.userInfo);
    }];
    %init(AQModernLifecycle, AQModernViewController = viewController);
    AQModernEnabled = AQModernAppearanceHookReady() && AQModernDisappearanceHookReady();
    if (AQModernEnabled) AQModernSetCancelHandler(AQModernCancelNative18);
    return AQModernEnabled;
}

%ctor {
    @autoreleasepool {
        if (![NSProcessInfo.processInfo.processName isEqualToString:@"AirDrop"]) return;
        NSLog(@"AirQuick: selection route=subject enabled=%d", AQInstallPortableUI());
    }
}
#endif
