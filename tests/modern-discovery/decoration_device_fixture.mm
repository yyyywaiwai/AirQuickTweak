// Standalone process only. Never calls the framework picker/decorate implementation.
#import "../../Sources/AirQuickTweak/AQModernDecoration.mm"
#import <stdio.h>

typedef uint32_t AQGetTagFn(const void *, const void *);
typedef void AQProjectFn(void *, const void *);

static int RunFixture(const AQDecorationSymbols &symbols, const uint32_t *failedTag) {
    AQMetadataResponse response = symbols.metadata(0);
    const void *metadata = response.metadata;
    if (!metadata || response.state != 0) { fprintf(stderr, "metadata unavailable\n"); return 1; }
    const void *const *slot = (const void *const *)metadata - 1;
    const uint8_t *vwt = (const uint8_t *)ptrauth_auth_data(*slot, ptrauth_key_process_independent_data,
                                                             ptrauth_blend_discriminator(slot, 0x2e3f));
    if (!vwt) return 2;
    size_t size = *(const size_t *)(vwt + 0x40);
    size_t align = (*(const uint32_t *)(vwt + 0x50) & 0xffu) + 1;
    if (size < 32 || size > 4096 || align > 256 || (align & (align - 1))) return 3;
    const void *tagSlot = vwt + 0x58, *projectSlot = vwt + 0x60;
    const void *injectSlot = vwt + 0x68, *destroySlot = vwt + 0x08;
    AQGetTagFn *getTag = (AQGetTagFn *)ptrauth_auth_function(*(void *const *)tagSlot, ptrauth_key_function_pointer,
                                                              ptrauth_blend_discriminator(tagSlot, 0xa3b5));
    AQProjectFn *project = (AQProjectFn *)ptrauth_auth_function(*(void *const *)projectSlot, ptrauth_key_function_pointer,
                                                                ptrauth_blend_discriminator(projectSlot, 0x041d));
    AQInjectFn *inject = (AQInjectFn *)ptrauth_auth_function(*(void *const *)injectSlot, ptrauth_key_function_pointer,
                                                              ptrauth_blend_discriminator(injectSlot, 0xb2e4));
    AQDestroyFn *destroy = (AQDestroyFn *)ptrauth_auth_function(*(void *const *)destroySlot, ptrauth_key_function_pointer,
                                                                 ptrauth_blend_discriminator(destroySlot, 0x04f8));
    if (!getTag || !project || !inject || !destroy || !failedTag || !symbols.bridgeString) return 4;
    void *value = NULL;
    if (posix_memalign(&value, MAX(align, sizeof(void *)), size)) return 5;
    const char *names[] = {"waiting", "sending", "sent", "cancelled", "failed-empty", "failed-japanese-debug", "failed-english", "waiting-debug"};
    bool success = true;
    for (unsigned i = 0; i < 8; ++i) {
        const uint32_t *tag = i < 4 ? symbols.tags[i] : (i == 7 ? symbols.tags[0] : failedTag);
        if (!tag) { success = false; break; }
        memset(value, 0, size);
        if (i == 1) { const double progress = 0.25; memcpy(value, &progress, sizeof(progress)); }
        if (i == 4) { const uint64_t emptyStringBits = UINT64_C(0xe000000000000000); memcpy((uint8_t *)value + 8, &emptyStringBits, 8); }
        uint8_t expected[32]; memcpy(expected, value, 32);
        if (i >= 5 && i <= 6) {
            NSString *message = i == 5 ? @"転送できませんでした" : @"Transfer failed with a long message";
            AQSwiftString string = symbols.bridgeString((__bridge const void *)message);
            memcpy(value, &string, sizeof(string)); memcpy(expected, &string, sizeof(string));
        }
        if (i == 5 || i == 7) {
            AQSwiftString debug = symbols.bridgeString((__bridge const void *)@"診断用");
            size_t offset = i == 5 ? 16 : 0;
            memcpy((uint8_t *)value + offset, &debug, sizeof(debug)); memcpy(expected + offset, &debug, sizeof(debug));
        }
        inject(value, *tag, metadata);
        bool ok = getTag(value, metadata) == *tag;
        project(value, metadata);
        ok = ok && memcmp(value, expected, i == 1 || (i >= 4 && i <= 6) ? 32 : 16) == 0;
        // Reconstitute the enum before calling its destroy witness.
        inject(value, *tag, metadata);
        destroy(value, metadata);
        printf("%s %s\n", names[i], ok ? "PASS" : "FAIL");
        success &= ok;
        if (!ok) break;
    }
    free(value);
    return success ? 0 : 6;
}

int main(int argc, const char **argv) { @autoreleasepool {
#if AQ_DECORATION_FIXTURE_MOCK
    if (argc != 2) { fprintf(stderr, "expected mock library path\n"); return 10; }
    void *h = dlopen(argv[1], RTLD_LAZY);
#else
    (void)argc; (void)argv;
    void *h = dlopen(AQDDPath, RTLD_LAZY);
#endif
    if (!h) { fprintf(stderr, "dlopen failed: %s\n", dlerror()); return 11; }
    AQDecorationSymbols symbols = {};
#if AQ_DECORATION_FIXTURE_MOCK
    symbols.metadata = (AQMetadataAccessor *)dlsym(h, "$s17DeviceDiscoveryUI21_DDEndpointDecorationOMa");
    symbols.bridgeString = (AQBridgeStringFn *)dlsym(RTLD_DEFAULT, "$sSS10FoundationE36_unconditionallyBridgeFromObjectiveCySSSo8NSStringCSgFZ");
    const char *names[] = {"$s17DeviceDiscoveryUI21_DDEndpointDecorationO7waitingyACSSSg_tcACmFWC", "$s17DeviceDiscoveryUI21_DDEndpointDecorationO7sendingyACSdSg_SSSgtcACmFWC", "$s17DeviceDiscoveryUI21_DDEndpointDecorationO4sentyACSSSg_tcACmFWC", "$s17DeviceDiscoveryUI21_DDEndpointDecorationO9cancelledyACSSSg_tcACmFWC"};
    for (unsigned i=0; i<4; ++i) symbols.tags[i] = (const uint32_t *)dlsym(h, names[i]);
    if (!symbols.metadata || !symbols.tags[0] || !symbols.tags[1] || !symbols.tags[2] || !symbols.tags[3]) { dlclose(h); return 12; }
#else
    if (!AQResolve(&symbols)) { fprintf(stderr, "image UUID or symbol preflight failed\n"); dlclose(h); return 12; }
#endif
    const uint32_t *failed = (const uint32_t *)dlsym(h, "$s17DeviceDiscoveryUI21_DDEndpointDecorationO6failedyACSS_SSSgtcACmFWC");
    int result = RunFixture(symbols, failed);
    dlclose(h);
    return result;
} }
