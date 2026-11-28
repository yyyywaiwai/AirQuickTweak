#import "app_endpoint_fixture.h"
#import <dlfcn.h>
#import <string.h>

// Only an independently launched test executable may call these functions.
static const char *const kBrowserType = "_aqappfixture._tcp";
static const char *const kService = "com.airquick.fixture";
static const char *const kName = "AirQuick Fixture";
static const char *const kModel = "AirQuick Fixture Model";
static const uuid_t kUUID = {0x40, 0x12, 0x34, 0x56, 0x78, 0x9a, 0x4b, 0xcd,
                             0x8e, 0xf0, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc};

static nw_browser_t capturedBrowser;
static nw_browser_browse_results_changed_handler_t capturedHandler;
static void (*originalSetHandler)(nw_browser_t, nw_browser_browse_results_changed_handler_t);
// Candidate prototypes follow iOS 17.0 instruction-level evidence; not SDK declarations.
static void *(*createApplicationEndpoint)(const char *, const uint8_t *);
static void (*setName)(nw_endpoint_t, const char *);
static void (*setModel)(nw_endpoint_t, const char *);
static const char *(*getName)(nw_endpoint_t);
static const char *(*getModel)(nw_endpoint_t);
static void (*getServiceIdentifier)(nw_endpoint_t, uint8_t *);
static void (*setEndpointTXT)(nw_endpoint_t, nw_txt_record_t);
static void *(*createResult)(nw_endpoint_t);
static void (*setResultTXT)(nw_browse_result_t, nw_txt_record_t);

static void fixtureSetHandler(nw_browser_t browser, nw_browser_browse_results_changed_handler_t handler) {
    nw_browse_descriptor_t descriptor = nw_browser_copy_browse_descriptor(browser);
    const char *type = descriptor ? nw_browse_descriptor_get_bonjour_service_type(descriptor) : NULL;
    if (type && strcmp(type, kBrowserType) == 0) {
        capturedBrowser = browser;
        capturedHandler = [handler copy];
    }
    originalSetHandler(browser, handler);
}

int AQAppFixtureInstall(void) {
    void *substrate = dlopen("/var/jb/usr/lib/libsubstrate.dylib", RTLD_NOW | RTLD_LOCAL);
    void (*hookFunction)(void *, void *, void **) = substrate ? dlsym(substrate, "MSHookFunction") : NULL;
    void *target = dlsym(RTLD_DEFAULT, "nw_browser_set_browse_results_changed_handler");
    createApplicationEndpoint = dlsym(RTLD_DEFAULT, "nw_endpoint_create_application_service");
    setName = dlsym(RTLD_DEFAULT, "nw_endpoint_set_device_name");
    setModel = dlsym(RTLD_DEFAULT, "nw_endpoint_set_device_model");
    getName = dlsym(RTLD_DEFAULT, "nw_endpoint_get_device_name");
    getModel = dlsym(RTLD_DEFAULT, "nw_endpoint_get_device_model");
    getServiceIdentifier = dlsym(RTLD_DEFAULT, "nw_endpoint_get_service_identifier");
    setEndpointTXT = dlsym(RTLD_DEFAULT, "nw_endpoint_set_txt_record");
    createResult = dlsym(RTLD_DEFAULT, "nw_browse_result_create");
    setResultTXT = dlsym(RTLD_DEFAULT, "nw_browse_result_set_txt_record_object");
    if (!hookFunction || !target || !createApplicationEndpoint || !setName || !setModel || !getName ||
        !getModel || !getServiceIdentifier || !setEndpointTXT || !createResult || !setResultTXT) return 1;
    hookFunction(target, (void *)fixtureSetHandler, (void **)&originalSetHandler);
    return originalSetHandler ? 0 : 2;
}

static BOOL hasTXTValue(nw_txt_record_t txt, const char *key, const char *expected) {
    if (!txt) return NO;
    return nw_txt_record_access_key(txt, key, ^bool(const char *actualKey, nw_txt_record_find_key_t found,
                                                    const uint8_t *value, size_t length) {
        (void)actualKey;
        (void)found;
        return value && length == strlen(expected) && memcmp(value, expected, length) == 0;
    });
}

NSString *AQAppFixtureCheckEndpoint(nw_endpoint_t endpoint) {
    if (!endpoint || !getName || !getModel || !getServiceIdentifier) return nil;
    const char *name = getName(endpoint), *model = getModel(endpoint);
    if (!name || strcmp(name, kName) || !model || strcmp(model, kModel)) return nil;
    uuid_t actual = {0};
    getServiceIdentifier(endpoint, actual);
    if (memcmp(actual, kUUID, sizeof(actual))) return nil;
    if (!hasTXTValue(nw_endpoint_copy_txt_record(endpoint), "deviceRelationship", "2")) return nil;
    return [[NSUUID alloc] initWithUUIDBytes:actual].UUIDString;
}

int AQAppFixtureInject(void) {
    if (!capturedBrowser || !capturedHandler) return 3;
    // shortcut: private create ownership is unknown; retain for this one-shot process and audit before reuse.
    nw_endpoint_t endpoint = (__bridge nw_endpoint_t)createApplicationEndpoint(kService, kUUID);
    if (!endpoint) return 4;
    setName(endpoint, kName);
    setModel(endpoint, kModel);
    nw_txt_record_t endpointTXT = nw_txt_record_create_dictionary();
    nw_txt_record_t resultTXT = nw_txt_record_create_dictionary();
    if (!endpointTXT || !resultTXT ||
        !nw_txt_record_set_key(endpointTXT, "deviceRelationship", (const uint8_t *)"2", 1) ||
        !nw_txt_record_set_key(resultTXT, "fixture", (const uint8_t *)"result", 6)) return 5;
    setEndpointTXT(endpoint, endpointTXT);
    if (!AQAppFixtureCheckEndpoint(endpoint)) return 6;
    nw_browse_result_t result = (__bridge nw_browse_result_t)createResult(endpoint);
    if (!result) return 7;
    setResultTXT(result, resultTXT);
    if (!hasTXTValue(nw_browse_result_copy_txt_record_object(result), "fixture", "result") ||
        !AQAppFixtureCheckEndpoint(nw_browse_result_copy_endpoint(result))) return 8;
    ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))capturedHandler)(NULL, result, true);
    return 0;
}


// Raw function pointers prevent ARC from inventing a private return convention.
typedef void *(*AQFixtureRetain)(void *);
typedef void (*AQFixtureRelease)(void *);

static NSString *AQFixtureProbeOwnership(const char *label, void * (^create)(void),
                                          AQFixtureRetain retainObject, AQFixtureRelease releaseObject,
                                          BOOL releaseCreateReference) {
    __weak id weakObject = nil;
    void *raw = NULL;
    BOOL aliveBeforeDrain = NO;
    @autoreleasepool {
        raw = create();
        if (!raw) return [NSString stringWithFormat:@"%s: create returned NULL", label];
        weakObject = (__bridge id)raw;
        retainObject(raw); // An independent hold protects a +0 object through the drain.
        aliveBeforeDrain = weakObject != nil;
    }
    BOOL aliveAfterDrain = weakObject != nil;
    releaseObject(raw); // Release only the independent hold, not the uncertain original.
    BOOL aliveAfterExtraRelease = weakObject != nil;
    if (!aliveBeforeDrain || !aliveAfterDrain) {
        return [NSString stringWithFormat:@"%s: INCONCLUSIVE weak-reference or extra-retain failure", label];
    }
    if (!aliveAfterExtraRelease) {
        return [NSString stringWithFormat:@"%s: +0 observed after pool drain", label];
    }
    if (!releaseCreateReference) {
        // A framework-owned reference is indistinguishable from a +1 return here.
        return [NSString stringWithFormat:@"%s: INCONCLUSIVE survived; original not released", label];
    }
    releaseObject(raw); // Private release is an explicit one-shot static-ABI experiment, never production.
    return [NSString stringWithFormat:@"%s: create-reference release; weak %@", label,
            weakObject == nil ? @"cleared" : @"still alive (other owner)" ];
}

NSString *AQAppFixtureOwnershipReport(void) {
    BOOL releasePrivate = [NSProcessInfo.processInfo.environment[@"AQ_FIXTURE_RELEASE_PRIVATE_CREATE"] isEqual:@"1"];
    void *(*endpointFactory)(const char *, const uint8_t *) =
        dlsym(RTLD_DEFAULT, "nw_endpoint_create_application_service");
    void *(*resultFactory)(nw_endpoint_t) = dlsym(RTLD_DEFAULT, "nw_browse_result_create");
    void *(*publicFactory)(const char *, const char *) = dlsym(RTLD_DEFAULT, "nw_endpoint_create_host");
    AQFixtureRetain retainObject = dlsym(RTLD_DEFAULT, "objc_retain");
    AQFixtureRelease releaseObject = dlsym(RTLD_DEFAULT, "objc_release");
    if (!endpointFactory || !resultFactory || !publicFactory || !retainObject || !releaseObject) {
        return @"INCONCLUSIVE missing symbols";
    }
    NSString *control = AQFixtureProbeOwnership("public endpoint", ^void *{
        return publicFactory("aq-ownership-control.invalid", "12345");
    }, retainObject, releaseObject, YES);
    NSString *endpoint = AQFixtureProbeOwnership("private application endpoint", ^void *{
        return endpointFactory(kService, kUUID);
    }, retainObject, releaseObject, releasePrivate);
    // Keep a separate public endpoint alive; the result stores a strong endpoint reference.
    nw_endpoint_t input = nw_endpoint_create_host("aq-ownership-result.invalid", "12345");
    NSString *result = input ? AQFixtureProbeOwnership("private browse result", ^void *{
        return resultFactory(input);
    }, retainObject, releaseObject, releasePrivate) : @"private browse result: input returned NULL";
    return [@[control, endpoint, result] componentsJoinedByString:@"\n"];
}
