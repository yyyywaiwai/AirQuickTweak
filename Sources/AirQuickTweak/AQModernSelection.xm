#import "AQModernSelection.h"
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <string.h>

// UIActivity.init creates a fresh UUID per instance (iOS 17 ShareSheet 0x1a3710880).
// Its full host-side meaning remains unverified; other encoded request fields must match.
static thread_local BOOL AQItemRequestFromQS;
static BOOL AQItemRequestObservationInstalled;
@interface NSObject (AQItemRequestPrivate)
- (void)setActivityUUID:(NSUUID *)uuid;
@end
@interface AQModernNavigation : NSObject
- (void)airDropViewServiceRequestingSharedItemsWithDataRequest:(id)request completionHandler:(void (^)(id))completion;
@end
@interface AQItemRequestCache : NSObject
@property(nonatomic, copy) NSData *fingerprint;
@property(nonatomic, strong) id firstRequest;
@property(nonatomic, strong) id itemData;
@property(nonatomic, strong) NSMutableArray *waiters;
@property(nonatomic) BOOL pending;
@property(nonatomic) BOOL timeoutArmed;
@property(nonatomic) BOOL qsInvolved;
@property(nonatomic) BOOL nativeSeen;
@property(nonatomic) BOOL nativeUncacheable;
@property(nonatomic) uint64_t generation;
@end
@implementation AQItemRequestCache @end
static NSMapTable<id, AQItemRequestCache *> *AQItemCaches;
static AQItemRequestCache *AQCacheForNavigation(id navigation) {
    @synchronized (AQItemRequestCache.class) { return [AQItemCaches objectForKey:navigation]; }
}
void AQModernItemCacheEnd(id navigation) {
    if (!NSThread.isMainThread || !navigation) return;
    AQItemRequestCache *cache;
    @synchronized (AQItemRequestCache.class) {
        cache = [AQItemCaches objectForKey:navigation];
        [AQItemCaches removeObjectForKey:navigation];
    }
    cache.pending = NO; cache.generation++;
    NSArray *waiters = [cache.waiters copy]; [cache.waiters removeAllObjects];
    for (void (^waiter)(id) in waiters) waiter(nil);
}
void AQModernItemCacheBegin(id navigation) {
    if (!NSThread.isMainThread || !navigation) return;
    AQModernItemCacheEnd(navigation);
    AQItemRequestCache *cache = [AQItemRequestCache new];
    cache.waiters = [NSMutableArray array];
    @synchronized (AQItemRequestCache.class) {
        if (!AQItemCaches) AQItemCaches = [NSMapTable weakToStrongObjectsMapTable];
        [AQItemCaches setObject:cache forKey:navigation];
    }
}
static void AQArmItemTimeout(AQItemRequestCache *cache, id navigation) {
    if (cache.timeoutArmed) return;
    cache.timeoutArmed = YES;
    uint64_t generation = cache.generation;
    __weak id weakNavigation = navigation;
#if AQ_ITEM_CACHE_TEST
    const int64_t timeout = NSEC_PER_SEC / 10;
#else
    const int64_t timeout = 14 * NSEC_PER_SEC;
#endif
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, timeout), dispatch_get_main_queue(), ^{
        id nav = weakNavigation;
        if (!nav || AQCacheForNavigation(nav) != cache || !cache.pending || cache.generation != generation) return;
        cache.pending = NO; cache.timeoutArmed = NO; cache.generation++;
        NSArray *waiters = [cache.waiters copy]; [cache.waiters removeAllObjects];
        for (void (^waiter)(id) in waiters) waiter(nil);
    });
}
static NSData *AQItemRequestFingerprint(id request) {
    Class cls = NSClassFromString(@"UISUIActivityExtensionItemDataRequest");
    if (!cls || [request class] != cls || ![request conformsToProtocol:@protocol(NSSecureCoding)] ||
        ![request respondsToSelector:@selector(setActivityUUID:)]) return nil;
    @try {
        NSError *error = nil;
        NSData *encoded = [NSKeyedArchiver archivedDataWithRootObject:request requiringSecureCoding:YES error:&error];
        if (error || !encoded || encoded.length > 1024 * 1024) return nil;
        id copy = [NSKeyedUnarchiver unarchivedObjectOfClass:cls fromData:encoded error:&error];
        if (error || [copy class] != cls || ![copy respondsToSelector:@selector(setActivityUUID:)]) return nil;
        NSMethodSignature *sig = [copy methodSignatureForSelector:@selector(setActivityUUID:)];
        if (!sig || sig.numberOfArguments != 3 || strcmp(sig.methodReturnType, @encode(void)) || [sig getArgumentTypeAtIndex:2][0] != '@') return nil;
        // Only normalize the generated instance correlation UUID; compare every encoded field.
        [copy setActivityUUID:nil];
        NSData *fingerprint = [NSKeyedArchiver archivedDataWithRootObject:copy requiringSecureCoding:YES error:&error];
        return !error && fingerprint.length && fingerprint.length <= 1024 * 1024 ? fingerprint : nil;
    } @catch (__unused NSException *exception) { return nil; }
}
static int AQRequestFieldMatches(id first, id second, NSString *key) {
    if (!first || !second || [first class] != [second class]) return -1;
    @try {
        id a = [first valueForKey:key], b = [second valueForKey:key];
        return a == b || [a isEqual:b] ? 1 : 0;
    } @catch (__unused NSException *exception) { return -1; }
}
static void AQHandleItemRequest(id navigation, id request, void (^completion)(id), BOOL fromQS, void (^original)(id, void (^)(id))) {
    NSLog(@"AirQuick: item request origin=%d phase=0 callback=%d", fromQS ? 1 : 0, completion != nil);
    if (!completion) { original(request, completion); return; }
    AQItemRequestCache *cache = AQCacheForNavigation(navigation);
    if (!cache) { original(request, completion); return; }
    NSData *fingerprint = AQItemRequestFingerprint(request);
    // Until QS participates, preserve every native callback and native request route.
    if (!fromQS && !cache.qsInvolved) {
        if (cache.nativeSeen || !fingerprint) {
            cache.nativeSeen = YES; cache.nativeUncacheable = YES;
            cache.pending = NO; cache.generation++; cache.fingerprint = nil; cache.firstRequest = nil; cache.itemData = nil;
            original(request, completion);
            return;
        }
        cache.nativeSeen = YES; cache.fingerprint = fingerprint; cache.firstRequest = request; cache.pending = YES;
        uint64_t generation = ++cache.generation;
        __weak id weakNavigation = navigation;
        NSObject *onceLock = [NSObject new]; __block BOOL delivered = NO;
        original(request, ^(id itemData) {
            @synchronized (onceLock) { if (delivered) return; delivered = YES; }
            NSLog(@"AirQuick: item request origin=0 phase=1 present=%d", itemData != nil);
            completion(itemData);
            dispatch_async(dispatch_get_main_queue(), ^{
                id nav = weakNavigation;
                if (!nav || AQCacheForNavigation(nav) != cache || !cache.pending || cache.generation != generation) return;
                cache.pending = NO; cache.timeoutArmed = NO;
                Class itemClass = NSClassFromString(@"UISUIActivityExtensionItemData");
                id value = itemClass && [itemData isKindOfClass:itemClass] ? itemData : nil;
                cache.itemData = value;
                // A failed native response cannot be replayed or safely re-requested for QS.
                if (!value) cache.nativeUncacheable = YES;
                NSArray *waiters = [cache.waiters copy]; [cache.waiters removeAllObjects];
                for (void (^waiter)(id) in waiters) waiter(value);
            });
        });
        return;
    }
    if (cache.nativeUncacheable || !fingerprint || (cache.fingerprint && ![cache.fingerprint isEqualToData:fingerprint]) || cache.waiters.count >= 8) {
        NSLog(@"AirQuick: item cache match=0 inspectable=%d type=%d metadata=%d previews=%d thumbnail=%d attachment=%d promise=%d category=%d",
              fingerprint != nil, AQRequestFieldMatches(cache.firstRequest, request, @"activityType"),
              AQRequestFieldMatches(cache.firstRequest, request, @"activitySpecificMetadata"),
              AQRequestFieldMatches(cache.firstRequest, request, @"maxPreviews"),
              AQRequestFieldMatches(cache.firstRequest, request, @"wantsThumbnailItemData"),
              AQRequestFieldMatches(cache.firstRequest, request, @"wantsAttachmentURLItemData"),
              AQRequestFieldMatches(cache.firstRequest, request, @"activitySupportsPromiseURLs"),
              AQRequestFieldMatches(cache.firstRequest, request, @"activityCategory"));
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
        return;
    }
    if (fromQS) cache.qsInvolved = YES;
    NSLog(@"AirQuick: item cache match=1 ready=%d", cache.itemData != nil);
    if (cache.itemData) {
        __weak id weakNavigation = navigation;
        dispatch_async(dispatch_get_main_queue(), ^{
            id nav = weakNavigation;
            completion(nav && AQCacheForNavigation(nav) == cache ? cache.itemData : nil);
        });
        return;
    }
    [cache.waiters addObject:[completion copy]];
    __weak id weakNavigation = navigation;
    if (cache.pending) { AQArmItemTimeout(cache, navigation); return; }
    cache.fingerprint = fingerprint;
    cache.firstRequest = request;
    cache.pending = YES;
    uint64_t generation = ++cache.generation;
    AQArmItemTimeout(cache, navigation);
    original(request, ^(id itemData) {
        NSLog(@"AirQuick: item request origin=%d phase=1 present=%d", fromQS ? 1 : 0, itemData != nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            id nav = weakNavigation;
            if (!nav || AQCacheForNavigation(nav) != cache || !cache.pending || cache.generation != generation) return;
            cache.pending = NO; cache.timeoutArmed = NO;
            Class itemClass = NSClassFromString(@"UISUIActivityExtensionItemData");
            id value = itemClass && [itemData isKindOfClass:itemClass] ? itemData : nil;
            cache.itemData = value;
            NSArray *waiters = [cache.waiters copy]; [cache.waiters removeAllObjects];
            for (void (^waiter)(id) in waiters) waiter(value);
        });
    });
}

%group AQModernItemRequest
%hook AQModernNavigation
- (void)airDropViewServiceRequestingSharedItemsWithDataRequest:(id)request completionHandler:(void (^)(id))completion {
    if (!&%orig) { if (completion) completion(nil); return; }
    id navigation = self;
    void (^original)(id, void (^)(id)) = ^(id value, void (^reply)(id)) {
        %orig(value, reply);
    };
    BOOL fromQS = AQItemRequestFromQS;
    if (NSThread.isMainThread || !completion) { AQHandleItemRequest(navigation, request, completion, fromQS, original); return; }
    AQItemRequestCache *cache = AQCacheForNavigation(navigation);
    if (!cache) { original(request, completion); return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (AQCacheForNavigation(navigation) != cache) {
            // An old, native-only request still belongs to its original caller. Never
            // attach it to the new session; forward rather than synthesize failure.
            if (!fromQS && !cache.qsInvolved) original(request, completion);
            else completion(nil);
            return;
        }
        AQHandleItemRequest(navigation, request, completion, fromQS, original);
    });
}
static BOOL AQItemRequestHookReady(void) { return &%orig != NULL; }
%end
%end

BOOL AQModernInstallItemRequestObservation(Class navigation) {
    SEL selector = sel_registerName("airDropViewServiceRequestingSharedItemsWithDataRequest:completionHandler:");
    Method method = navigation ? class_getInstanceMethod(navigation, selector) : NULL;
    NSMethodSignature *signature = method ? [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)] : nil;
    if (!signature || signature.numberOfArguments != 4 || strcmp(signature.methodReturnType, @encode(void)) ||
        [signature getArgumentTypeAtIndex:2][0] != '@' || [signature getArgumentTypeAtIndex:2][1] == '?' ||
        strncmp([signature getArgumentTypeAtIndex:3], "@?", 2)) return NO;
    if (AQItemRequestObservationInstalled) return YES;
    %init(AQModernItemRequest, AQModernNavigation = navigation);
    AQItemRequestObservationInstalled = AQItemRequestHookReady();
    return AQItemRequestObservationInstalled;
}

@interface AQModernActivity : NSObject
- (void)setMaxPreviews:(NSUInteger)count;
- (id)itemDataRequest;
@end
@interface AQModernController : NSObject
- (id)navigationController;
@end
BOOL AQModernRequestItemData(id controller, void (^completion)(id)) {
    if (!NSThread.isMainThread || !completion || ![controller respondsToSelector:@selector(navigationController)]) return NO;
    AQModernNavigation *navigation = [(AQModernController *)controller navigationController];
    Class activityClass = NSClassFromString(@"AirDropExtensionActivity") ?: NSClassFromString(@"UIAirDropActivity");
    SEL requestSelector = @selector(airDropViewServiceRequestingSharedItemsWithDataRequest:completionHandler:);
    NSMethodSignature *signature = [navigation methodSignatureForSelector:requestSelector];
    if (!activityClass || ![navigation respondsToSelector:requestSelector] || signature.numberOfArguments != 4 || signature.methodReturnType[0] != 'v' || [signature getArgumentTypeAtIndex:2][0] != '@' || strncmp([signature getArgumentTypeAtIndex:3], "@?", 2)) return NO;
    AQModernActivity *activity = [activityClass new];
    if (![activity respondsToSelector:@selector(setMaxPreviews:)] || ![activity respondsToSelector:@selector(itemDataRequest)]) return NO;
    [activity setMaxPreviews:3];
    id request = [activity itemDataRequest];
    if (!request) return NO;
    __block BOOL completed = NO;
    BOOL previousOrigin = AQItemRequestFromQS;
    AQItemRequestFromQS = YES;
    @try {
        [navigation airDropViewServiceRequestingSharedItemsWithDataRequest:request completionHandler:^(id data) {
            @synchronized (activity) {
                if (completed) return;
                completed = YES;
            }
            dispatch_async(dispatch_get_main_queue(), ^{ completion(data); });
        }];
    } @finally { AQItemRequestFromQS = previousOrigin; }
    return YES;
}
