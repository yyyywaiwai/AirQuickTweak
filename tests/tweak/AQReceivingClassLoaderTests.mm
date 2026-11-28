#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#include <assert.h>

static Class availableTransfer, transferAfterLoad;
static BOOL loadSucceeds, invoked;
static NSUInteger loads, rejections;
static int frameworkHandle;
static Class AQFixtureClassFromString(NSString *name);
static void *AQFixtureDlopen(const char *path, int flags);
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    *original = method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
}
#define AQ_RECEIVING_TEST 1
#define NSClassFromString AQFixtureClassFromString
#define dlopen AQFixtureDlopen
#import "AQReceiving.inc"
#undef dlopen
#undef NSClassFromString

static Class AQFixtureClassFromString(NSString *name) {
    if ([name isEqual:@"CRKConcreteSharingAirDropTransfer"]) return availableTransfer;
    return NSClassFromString(name);
}
static void *AQFixtureDlopen(const char *path, int flags) {
    assert(!strcmp(path, "/System/Library/PrivateFrameworks/ClassroomKit.framework/ClassroomKit"));
    assert(flags == (RTLD_NOW | RTLD_LOCAL));
    loads++;
    if (!loadSucceeds) return NULL;
    availableTransfer = transferAfterLoad;
    return &frameworkHandle;
}

@interface AQNearbyBridge : NSObject
+ (instancetype)shared;
@end
@implementation AQNearbyBridge
+ (instancetype)shared {
    static AQNearbyBridge *instance;
    if (!instance) instance = [self new];
    return instance;
}
- (void)respondToTransfer:(NSString *)identifier accept:(BOOL)accept destination:(NSURL *)destination {
    assert([identifier isEqual:@"unavailable-class"] && !accept && !destination);
    rejections++;
}
@end

@interface AQLoaderTransferFixture : NSObject
@end
@implementation AQLoaderTransferFixture
- (instancetype)initWithAutoAccept:(BOOL)accept hideProgress:(BOOL)hidden senderName:(id)name previewImageData:(id)preview bundleID:(id)bundle sourceBundleID:(id)source itemsDescription:(id)description fileURLs:(id)urls resultHandler:(void (^)(void))handler {
    (void)accept; (void)hidden; (void)name; (void)preview; (void)bundle;
    (void)source; (void)description; (void)urls; (void)handler;
    invoked = YES;
    return self;
}
- (id)identifier { invoked = YES; return nil; }
- (id)manager { invoked = YES; return nil; }
- (id)transferInfoDictionary { invoked = YES; return nil; }
- (void)invalidate { invoked = YES; }
@end

static NSString *const initializer = @"initWithAutoAccept:hideProgress:senderName:previewImageData:bundleID:sourceBundleID:itemsDescription:fileURLs:resultHandler:";
// iOS 16.7.9 ClassroomKit static metadata and receive-modern.jsonl (iOS 17.0) agree.
static NSString *const initializerEncoding = @"@80@0:8B16B20@24@32@40@48@56@64@?72";
static Class AQTransferFixture(NSDictionary<NSString *, id> *overrides) {
    static NSUInteger index;
    NSString *name = [NSString stringWithFormat:@"AQLoaderTransfer%lu", (unsigned long)++index];
    Class cls = objc_allocateClassPair(NSObject.class, name.UTF8String, 0);
    assert(cls);
    NSMutableDictionary *types = [@{initializer: initializerEncoding, @"identifier": @"@16@0:8",
        @"manager": @"@16@0:8", @"transferInfoDictionary": @"@16@0:8", @"invalidate": @"v16@0:8"} mutableCopy];
    [types addEntriesFromDictionary:overrides];
    for (NSString *selectorName in types) {
        id encoding = types[selectorName];
        if (encoding == NSNull.null) continue;
        SEL selector = NSSelectorFromString(selectorName);
        Method method = class_getInstanceMethod(AQLoaderTransferFixture.class, selector);
        assert(method && class_addMethod(cls, selector, method_getImplementation(method), [encoding UTF8String]));
    }
    objc_registerClassPair(cls);
    return cls;
}
static void AQResetLoader(Class present, Class afterLoad, BOOL success) {
    availableTransfer = present;
    transferAfterLoad = afterLoad;
    loadSucceeds = success;
    AQClassroomFramework = NULL;
    loads = 0;
    invoked = NO;
}

int main(void) { @autoreleasepool {
    Class ios16 = AQTransferFixture(@{}), ios17 = AQTransferFixture(@{});
    AQResetLoader(ios17, Nil, NO);
    assert(AQReceivingTransferClass() == ios17 && loads == 0 && !AQClassroomFramework);
    assert(!invoked);

    AQResetLoader(Nil, ios16, YES);
    assert(AQReceivingTransferClass() == ios16 && loads == 1 && AQClassroomFramework == &frameworkHandle);
    assert(AQReceivingTransferClass() == ios16 && loads == 1 && !invoked);

    AQResetLoader(Nil, ios16, NO);
    assert(!AQReceivingTransferClass() && loads == 1 && !AQClassroomFramework);
    loadSucceeds = YES;
    assert(AQReceivingTransferClass() == ios16 && loads == 2 && !invoked);

    AQResetLoader(Nil, Nil, YES);
    assert(!AQReceivingTransferClass() && loads == 1 && AQClassroomFramework == &frameworkHandle);
    assert(!AQReceivingTransferClass() && loads == 1);
    availableTransfer = ios16;
    assert(AQReceivingTransferClass() == ios16 && loads == 1 && !invoked);

    NSArray<NSDictionary *> *incompatible = @[
        @{initializer: NSNull.null},
        @{initializer: @"v80@0:8B16B20@24@32@40@48@56@64@?72"},
        @{initializer: @"@80@0:8@16B20@24@32@40@48@56@64@?72"},
        @{initializer: @"@80@0:8B16@20@24@32@40@48@56@64@?72"},
        @{initializer: @"@80@0:8B16B20@?24@32@40@48@56@64@?72"},
        @{initializer: @"@80@0:8B16B20@24@32@40@48@56@64@72"},
        @{initializer: @"@72@0:8B16B20@24@32@40@48@56@64"},
        @{@"identifier": NSNull.null}, @{@"identifier": @"q16@0:8"},
        @{@"manager": NSNull.null}, @{@"manager": @"@?16@0:8"},
        @{@"transferInfoDictionary": NSNull.null}, @{@"transferInfoDictionary": @"@24@0:8@16"},
        @{@"invalidate": NSNull.null}, @{@"invalidate": @"@16@0:8"}, @{@"invalidate": @"v24@0:8@16"}
    ];
    for (NSDictionary *types in incompatible) {
        AQResetLoader(AQTransferFixture(types), ios16, YES);
        assert(!AQReceivingTransferClass() && loads == 0 && !invoked);
    }

    NSDictionary *event = @{@"id": @"unavailable-class", @"deviceName": @"Android", @"pin": @"1234",
        @"kind": @"files", @"files": @[@{@"name": @"example.txt", @"size": @1}]};
    incoming = [NSMutableDictionary dictionary];
    AQResetLoader(Nil, Nil, NO);
    AQConsent(event);
    assert(rejections == 1 && incoming.count == 0 && loads == 1 && !invoked);
    AQResetLoader(AQTransferFixture(@{initializer: @"v80@0:8B16B20@24@32@40@48@56@64@?72"}), Nil, NO);
    AQConsent(event);
    assert(rejections == 2 && incoming.count == 0 && loads == 0 && !invoked);
    puts("AQReceiving class loading, observed ABI, retry and fail-closed tests PASS");
} return 0; }
