#import "fixture.h"
#import <Foundation/Foundation.h>
#import <Network/Network.h>
#import <dlfcn.h>
#import <string.h>

static const char *const kType = "_aqfixture._tcp";
static const char *const kId = "airquick-fixture-id";
static nw_browser_t capturedBrowser;
static nw_browser_browse_results_changed_handler_t capturedHandler;
static void (*originalSetHandler)(nw_browser_t, nw_browser_browse_results_changed_handler_t);
static nw_browse_result_t (*createResult)(nw_endpoint_t);
static void (*setResultTXT)(nw_browse_result_t, nw_txt_record_t);
static void (*setDeviceID)(nw_endpoint_t, const char *);
static const char *(*getDeviceID)(nw_endpoint_t);

static void fixtureSetHandler(nw_browser_t browser, nw_browser_browse_results_changed_handler_t handler) {
    nw_browse_descriptor_t descriptor = nw_browser_copy_browse_descriptor(browser);
    const char *type = descriptor ? nw_browse_descriptor_get_bonjour_service_type(descriptor) : NULL;
    fprintf(stderr, "fixture hook: descriptor=%s\n", type ?: "<non-bonjour>");
    if (type && strcmp(type, kType) == 0) {
        capturedBrowser = browser;
        capturedHandler = [handler copy];
    }
    originalSetHandler(browser, handler);
}

int AQInstallFixtureHook(void) {
    void *substrate = dlopen("/var/jb/usr/lib/libsubstrate.dylib", RTLD_NOW | RTLD_LOCAL);
    void (*hookFunction)(void *, void *, void **) = substrate ? dlsym(substrate, "MSHookFunction") : NULL;
    void *target = dlsym(RTLD_DEFAULT, "nw_browser_set_browse_results_changed_handler");
    createResult = dlsym(RTLD_DEFAULT, "nw_browse_result_create");
    setResultTXT = dlsym(RTLD_DEFAULT, "nw_browse_result_set_txt_record_object");
    setDeviceID = dlsym(RTLD_DEFAULT, "nw_endpoint_set_device_id");
    getDeviceID = dlsym(RTLD_DEFAULT, "nw_endpoint_get_device_id");
    if (!hookFunction || !target || !createResult || !setResultTXT || !setDeviceID || !getDeviceID) return 1;
    hookFunction(target, (void *)fixtureSetHandler, (void **)&originalSetHandler);
    return originalSetHandler ? 0 : 2;
}

int AQInjectFixtureResult(void) {
    if (!capturedBrowser || !capturedHandler) return 3;
    nw_endpoint_t endpoint = nw_endpoint_create_bonjour_service("airquick-fixture", kType, "local.");
    if (!endpoint) return 4;
    setDeviceID(endpoint, kId);
    const char *actualID = getDeviceID(endpoint);
    if (!actualID || strcmp(actualID, kId) != 0) return 5;
    nw_browse_result_t result = createResult(endpoint);
    nw_txt_record_t txt = nw_txt_record_create_dictionary();
    if (!result || !txt) return 6;
    nw_endpoint_t copiedEndpoint = nw_browse_result_copy_endpoint(result);
    const char *copiedID = copiedEndpoint ? getDeviceID(copiedEndpoint) : NULL;
    if (!copiedID || strcmp(copiedID, kId) != 0) return 9;
    if (!nw_txt_record_set_key(txt, "aqprobe", (const uint8_t *)"ok", 2)) return 7;
    setResultTXT(result, txt);
    nw_txt_record_t copy = nw_browse_result_copy_txt_record_object(result);
    if (!copy) return 8;
    ((void (^)(nw_browse_result_t _Nullable, nw_browse_result_t _Nullable, bool))capturedHandler)(NULL, result, true);
    return 0;
}
