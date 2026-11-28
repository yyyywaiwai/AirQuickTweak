#import "AQModernDecoration.h"
#import <dlfcn.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <ptrauth.h>
#import <math.h>

// The enum payload layout below is verified only against this iOS 17.0 image.
static const char *AQDDPath = "/System/Library/PrivateFrameworks/DeviceDiscoveryUI.framework/DeviceDiscoveryUI";
static const uuid_t AQDDUUID = {0xcf,0xd4,0x22,0x8b,0x64,0x60,0x33,0xab,0x8e,0xeb,0x72,0x2d,0xa1,0xb8,0xac,0xca};

typedef struct { const void *metadata; uintptr_t state; } AQMetadataResponse;
typedef AQMetadataResponse AQMetadataAccessor(uintptr_t) __attribute__((swiftcall));
typedef void AQDecorateFn(const void *, const void *, void * __attribute__((swift_context))) __attribute__((swiftcall));
typedef void AQInjectFn(void *, uint32_t, const void *);
typedef void AQDestroyFn(void *, const void *);
typedef uint32_t AQGetTagFn(const void *, const void *);
typedef struct { uintptr_t a, b; } AQSwiftString;
typedef AQSwiftString AQBridgeStringFn(const void *) __attribute__((swiftcall));
struct AQDecorationSymbols {
    AQMetadataAccessor *metadata;
    AQDecorateFn *decorate;
    const uint32_t *tags[5];
    AQBridgeStringFn *bridgeString;
};

typedef bool AQNativeProgressFn(void *, void *, uintptr_t, double, void *, void *);
typedef void AQNativeForgetFn(void *);
typedef void AQNativeSetCancelFn(void (*)(void *, void *));
static AQNativeProgressFn *AQNativeProgress;
static AQNativeForgetFn *AQNativeForget;
static AQNativeSetCancelFn *AQNativeSetCancel;
static void (*AQNativeCancelHandler)(void *, void *);
void AQModernSetCancelHandler(void (*handler)(void *, void *)) {
    if (!NSThread.isMainThread) return;
    AQNativeCancelHandler = handler;
    if (AQNativeSetCancel) AQNativeSetCancel(handler);
}
static void AQResolveNewProgress(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *descriptor = dlsym(RTLD_DEFAULT, "$s17DeviceDiscoveryUI07AirDropB4ViewVMn");
        Dl_info info = {};
        if (!descriptor || !dladdr(descriptor, &info) || !info.dli_fname) return;
        NSString *path = [NSString stringWithUTF8String:info.dli_fname];
        NSString *version = [path isEqualToString:@"/System/Library/PrivateFrameworks/DeviceDiscoveryUI.framework/DeviceDiscoveryUI"] ? @"18" :
            [path isEqualToString:@"/System/Library/Frameworks/DeviceDiscoveryUI.framework/DeviceDiscoveryUI"] ? @"27" : nil;
        if (!version) return;
        NSString *helper = [NSString stringWithFormat:@"/var/jb/usr/lib/AirQuickModernProgress%@.dylib", version];
        void *h = dlopen(helper.UTF8String, RTLD_NOW | RTLD_LOCAL);
        if (!h) return;
        AQNativeProgress = (AQNativeProgressFn *)dlsym(h, "AQModernRenderNative18");
        AQNativeForget = (AQNativeForgetFn *)dlsym(h, "AQModernForgetNative18");
        AQNativeSetCancel = (AQNativeSetCancelFn *)dlsym(h, "AQModernSetCancelNative18");
        if (!AQNativeProgress || !AQNativeForget || !AQNativeSetCancel) {
            AQNativeProgress = NULL; AQNativeForget = NULL; AQNativeSetCancel = NULL; dlclose(h);
        } else AQNativeSetCancel(AQNativeCancelHandler);
    });
}

void AQModernClearDecorations(id controller) {
    if (!NSThread.isMainThread || !controller) return;
    AQResolveNewProgress();
    if (AQNativeForget) AQNativeForget((__bridge void *)controller);
}

static BOOL AQHasExpectedImage(void *symbol) {
#if AQ_DECORATION_FIXTURE_MOCK
    return symbol != NULL;
#else
    Dl_info info = {};
    if (!symbol || !dladdr(ptrauth_strip(symbol, ptrauth_key_function_pointer), &info) || !info.dli_fbase) return NO;
    const struct mach_header_64 *header = (const struct mach_header_64 *)info.dli_fbase;
    if (header->magic != MH_MAGIC_64 || header->ncmds > 1024 || header->sizeofcmds > 1024 * 1024) return NO;
    const uint8_t *p = (const uint8_t *)(header + 1), *end = p + header->sizeofcmds;
    for (uint32_t i = 0; i < header->ncmds; i++) {
        if ((size_t)(end - p) < sizeof(struct load_command)) return NO;
        const struct load_command *cmd = (const struct load_command *)p;
        if (cmd->cmdsize < sizeof(*cmd) || (size_t)(end - p) < cmd->cmdsize) return NO;
        if (cmd->cmd == LC_UUID && cmd->cmdsize >= sizeof(struct uuid_command))
            return memcmp(((const struct uuid_command *)cmd)->uuid, AQDDUUID, sizeof(AQDDUUID)) == 0;
        p += cmd->cmdsize;
    }
    return NO;
#endif
}

static BOOL AQResolve(AQDecorationSymbols *symbols) {
#if AQ_DECORATION_FIXTURE_MOCK
    const char *path = getenv("AQ_DECORATION_MOCK_LIBRARY");
    if (!path) return NO;
#else
    const char *path = AQDDPath;
#endif
    void *h = dlopen(path, RTLD_LAZY | RTLD_LOCAL);
    if (!h) return NO;
    symbols->metadata = (AQMetadataAccessor *)dlsym(h, "$s17DeviceDiscoveryUI21_DDEndpointDecorationOMa");
    symbols->decorate = (AQDecorateFn *)dlsym(h, "$s17DeviceDiscoveryUI33_DDDevicePickerViewController_iOSC8decorate_4withy10Foundation4UUIDV_AA21_DDEndpointDecorationOtF");
    const char *names[] = {
        "$s17DeviceDiscoveryUI21_DDEndpointDecorationO7waitingyACSSSg_tcACmFWC",
        "$s17DeviceDiscoveryUI21_DDEndpointDecorationO7sendingyACSdSg_SSSgtcACmFWC",
        "$s17DeviceDiscoveryUI21_DDEndpointDecorationO4sentyACSSSg_tcACmFWC",
        "$s17DeviceDiscoveryUI21_DDEndpointDecorationO9cancelledyACSSSg_tcACmFWC",
        "$s17DeviceDiscoveryUI21_DDEndpointDecorationO6failedyACSS_SSSgtcACmFWC"
    };
    for (NSUInteger i = 0; i < 5; i++) symbols->tags[i] = (const uint32_t *)dlsym(h, names[i]);
    symbols->bridgeString = (AQBridgeStringFn *)dlsym(RTLD_DEFAULT, "$sSS10FoundationE36_unconditionallyBridgeFromObjectiveCySSSo8NSStringCSgFZ");
    BOOL valid = symbols->metadata && symbols->decorate && symbols->bridgeString && AQHasExpectedImage((void *)symbols->metadata);
    for (NSUInteger i = 0; i < 5; i++) {
        if (!symbols->tags[i]) { valid = NO; continue; }
        for (NSUInteger j = 0; j < i; j++) if (symbols->tags[j] && *symbols->tags[i] == *symbols->tags[j]) valid = NO;
    }
    if (!valid) dlclose(h); // A successful lookup stays loaded while values and calls are in use.
    return valid;
}

@interface AQDecorationController : NSObject
@property(nonatomic, readonly) NSArray *childViewControllers;
@property(nonatomic, readonly) id parentViewController;
@end

static void AQFindPicker(id controller, Class pickerClass, NSUInteger depth, NSHashTable *seen, NSMutableArray *found, BOOL *invalid) {
    if (!controller || depth > 8 || seen.count >= 256 || [seen containsObject:controller]) { *invalid = YES; return; }
    [seen addObject:controller];
    if (depth && [controller isKindOfClass:pickerClass]) [found addObject:controller];
    if (![controller respondsToSelector:@selector(childViewControllers)]) return;
    id children = [(AQDecorationController *)controller childViewControllers];
    if (![children isKindOfClass:NSArray.class] || [children count] > 64) { *invalid = YES; return; }
    for (id child in children) {
        if (![child respondsToSelector:@selector(parentViewController)] || [(AQDecorationController *)child parentViewController] != controller) { *invalid = YES; return; }
        AQFindPicker(child, pickerClass, depth + 1, seen, found, invalid);
        if (*invalid || found.count > 1) return;
    }
}

static BOOL AQApplyDecoration(id picker, NSUUID *uuid, AQModernDecorationState state, double progress,
                              NSString *failure, NSString *debug, const AQDecorationSymbols *symbols) {
    if (state == AQModernDecorationPreparing) state = AQModernDecorationWaiting;
    if ((NSUInteger)state > AQModernDecorationFailed || (state == AQModernDecorationSending && (!isfinite(progress) || progress < 0 || progress > 1)) ||
        (failure && (![failure isKindOfClass:NSString.class] || failure.length > 4096)) ||
        (debug && (![debug isKindOfClass:NSString.class] || debug.length > 4096)) ||
        (state == AQModernDecorationFailed && !failure)) return NO;
    AQMetadataResponse response = symbols->metadata(0);
    if (!response.metadata || response.state != 0) return NO;
    const void *metadata = response.metadata;
    const void *const *slot = (const void *const *)metadata - 1;
    const uint8_t *vwt = (const uint8_t *)ptrauth_auth_data(*slot, ptrauth_key_process_independent_data, ptrauth_blend_discriminator(slot, 0x2e3f));
    if (!vwt) return NO;
    size_t size = *(const size_t *)(vwt + 0x40), align = (*(const uint32_t *)(vwt + 0x50) & 0xffu) + 1;
    if (size < 32 || size > 4096 || align > 256 || (align & (align - 1))) return NO;
    const void *tagSlot = vwt + 0x58, *injectSlot = vwt + 0x68, *destroySlot = vwt + 0x08;
    AQGetTagFn *getTag = (AQGetTagFn *)ptrauth_auth_function(*(void *const *)tagSlot, ptrauth_key_function_pointer, ptrauth_blend_discriminator(tagSlot, 0xa3b5));
    AQInjectFn *inject = (AQInjectFn *)ptrauth_auth_function(*(void *const *)injectSlot, ptrauth_key_function_pointer, ptrauth_blend_discriminator(injectSlot, 0xb2e4));
    AQDestroyFn *destroy = (AQDestroyFn *)ptrauth_auth_function(*(void *const *)destroySlot, ptrauth_key_function_pointer, ptrauth_blend_discriminator(destroySlot, 0x04f8));
    if (!getTag || !inject || !destroy) return NO;
    void *value = NULL;
    if (posix_memalign(&value, MAX(align, sizeof(void *)), size)) return NO;
    memset(value, 0, size);
    if (state == AQModernDecorationSending) memcpy(value, &progress, sizeof(progress));
    if (state == AQModernDecorationFailed) {
        AQSwiftString text = symbols->bridgeString((__bridge const void *)failure);
        memcpy(value, &text, sizeof(text));
    }
    if (debug) {
        AQSwiftString text = symbols->bridgeString((__bridge const void *)debug);
        memcpy((uint8_t *)value + ((state == AQModernDecorationSending || state == AQModernDecorationFailed) ? 16 : 0), &text, sizeof(text));
    }
    uint32_t tag = *symbols->tags[state];
    inject(value, tag, metadata);
    BOOL ok = getTag(value, metadata) == tag;
    if (ok) {
        uuid_t bytes; [uuid getUUIDBytes:bytes];
        symbols->decorate(bytes, value, (__bridge void *)picker);
    }
    destroy(value, metadata);
    free(value);
    return ok;
}

BOOL AQModernRenderDecoration(id controller, NSUUID *uuid, AQModernDecorationState state, double progress, NSString *failure, NSString *debug) {
    if (!NSThread.isMainThread || !controller || ![uuid isKindOfClass:NSUUID.class]) return NO;
    static AQDecorationSymbols symbols;
    static BOOL resolved;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ resolved = AQResolve(&symbols); });
    if (!resolved) {
        AQResolveNewProgress();
        return AQNativeProgress && AQNativeProgress((__bridge void *)controller, (__bridge void *)uuid,
            state, progress, (__bridge void *)failure, (__bridge void *)debug);
    }
    Class pickerClass = NSClassFromString(@"DeviceDiscoveryUI._DDDevicePickerViewController_iOS");
    if (!pickerClass) return NO;
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableArray *found = [NSMutableArray array]; BOOL invalid = NO;
    AQFindPicker(controller, pickerClass, 0, seen, found, &invalid);
    return !invalid && found.count == 1 && AQApplyDecoration(found.firstObject, uuid, state, progress, failure, debug, &symbols);
}
