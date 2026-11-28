#import "AQNativeNode.h"
#import "AQDeviceIcon.h"
#import "AQHookSignature.h"
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>

@protocol AQNativeNodeAccess
@property(nonatomic, strong) id node;
@property(nonatomic) CGImageRef displayIcon;
@end

static void AQEnsureNativeNodeIcon(id node) {
    const char *arguments[] = {@encode(CGImageRef)};
    if (!AQMethodMatches([node class], @selector(setDisplayIcon:), arguments, 1) ||
        !AQMethodMatchesSignature([node class], @selector(displayIcon), @encode(CGImageRef), NULL, 0) ||
        [(id<AQNativeNodeAccess>)node displayIcon]) return;
    CGImageRef icon = AQCreateDeviceIcon();
    if (!icon) return;
    [(id<AQNativeNodeAccess>)node setDisplayIcon:icon];
    CGImageRelease(icon);
}

id AQCreateNativeNode(Class nodeClass, NSUUID *identifier) {
    const char *object[] = {"@"};
    if (![identifier isKindOfClass:NSUUID.class] || !nodeClass || class_isMetaClass(nodeClass) ||
        !AQMethodMatches(nodeClass, @selector(setNode:), object, 1) ||
        !AQMethodMatchesSignature(nodeClass, @selector(node), "@", NULL, 0)) return nil;
    auto create = (CFTypeRef (*)(CFAllocatorRef, CFStringRef, CFStringRef))dlsym(RTLD_DEFAULT, "SFNodeCreate");
    auto typeID = (CFTypeID (*)(void))dlsym(RTLD_DEFAULT, "SFNodeGetTypeID");
    if (!create || !typeID) return nil;
    CFTypeID expectedType = typeID();
    if (!expectedType) return nil;
    id node = [nodeClass new];
    if (![node isKindOfClass:nodeClass]) return nil;
    // Native hash/equality use the backing SFNode, not the mutable display metadata.
    NSString *identity = identifier.UUIDString;
    CFTypeRef backing = create(kCFAllocatorDefault, (__bridge CFStringRef)identity, (__bridge CFStringRef)identity);
    if (!backing) return nil;
    BOOL valid = CFGetTypeID(backing) == expectedType;
    if (valid) {
        [(id<AQNativeNodeAccess>)node setNode:(__bridge id)backing];
        valid = (__bridge CFTypeRef)[(id<AQNativeNodeAccess>)node node] == backing;
    }
    CFRelease(backing);
    if (valid) AQEnsureNativeNodeIcon(node);
    return valid ? node : nil;
}
