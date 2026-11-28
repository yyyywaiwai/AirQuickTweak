#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>
#import <objc/runtime.h>

static char AQFixtureIconKey;
static CGImageRef AQFixtureDisplayIcon(id node) {
    return (__bridge CGImageRef)objc_getAssociatedObject(node, &AQFixtureIconKey);
}
static void AQFixtureSetDisplayIcon(id node, CGImageRef image) {
    objc_setAssociatedObject(node, &AQFixtureIconKey, (__bridge id)image, OBJC_ASSOCIATION_RETAIN);
}

static const char *AQFixtureMissingSymbol;
static BOOL AQFixtureCreateFailure, AQFixtureWrongType, AQFixtureZeroType;
static NSUInteger AQFixtureCreateCalls;
static __weak id AQFixtureLastBacking;
static CFTypeRef AQFixtureSFNodeCreate(CFAllocatorRef allocator, CFStringRef displayName, CFStringRef realName) {
    AQFixtureCreateCalls++;
    NSCAssert(displayName && realName && CFEqual(displayName, realName), @"backing names contain only the immutable UUID");
    if (AQFixtureCreateFailure) return NULL;
    CFTypeRef value = AQFixtureWrongType ? (CFTypeRef)CFDataCreate(allocator, NULL, 0) :
        (CFTypeRef)CFStringCreateWithFormat(allocator, NULL, CFSTR("%@"), realName);
    AQFixtureLastBacking = (__bridge id)value;
    return value;
}
static CFTypeID AQFixtureSFNodeGetTypeID(void) { return AQFixtureZeroType ? 0 : CFStringGetTypeID(); }
static void *AQFixtureLookup(void *, const char *name) {
    if (AQFixtureMissingSymbol && !strcmp(name, AQFixtureMissingSymbol)) return NULL;
    if (!strcmp(name, "SFNodeCreate")) return (void *)AQFixtureSFNodeCreate;
    if (!strcmp(name, "SFNodeGetTypeID")) return (void *)AQFixtureSFNodeGetTypeID;
    return NULL;
}
#import "../../Sources/AirQuickTweak/AQDeviceIcon.mm"

#define dlsym AQFixtureLookup
#import "../../Sources/AirQuickTweak/AQNativeNode.mm"
#undef dlsym

static NSUInteger AQFixtureNativeHash(id backing) {
    NSCAssert(backing, @"shipping SFAirDropNode hash traps for a NULL backing node");
    return CFHash((__bridge CFTypeRef)backing);
}
