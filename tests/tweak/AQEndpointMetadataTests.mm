#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#include <assert.h>
#import "../../Sources/AirQuickTweak/AQDeviceIcon.mm"
#import "../../Sources/AirQuickTweak/AQModernDiscovery.h"

static BOOL failIcon, unavailable;
static CGImageRef AQFixtureCreateDeviceIcon(void) { return failIcon ? NULL : AQCreateDeviceIcon(); }
static NSUUID *ownedUUID;
static NSUInteger forwarded;
static IMP *stackOriginalSlot;
static NSInvocation *lastForwarded;
BOOL AQModernLookupUUID(NSUUID *uuid, NSString **deviceID) {
    if (deviceID) *deviceID = [uuid isEqual:ownedUUID] && !unavailable ? @"fixture-device" : nil;
    return [uuid isEqual:ownedUUID];
}
extern "C" void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original) {
    *original = method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
    if (selector == @selector(_forwardStackInvocation:)) stackOriginalSlot = original;
}
#define AQ_ENDPOINT_METADATA_TEST 1
#define AQCreateDeviceIcon AQFixtureCreateDeviceIcon
#import "AQEndpointMetadata.inc"
#undef AQCreateDeviceIcon

@interface _TtCO7Sharing20SFAirDropInvocations21FetchEndpointMetadata : NSObject @end
@implementation _TtCO7Sharing20SFAirDropInvocations21FetchEndpointMetadata @end
@interface AQMetadataSubclass : _TtCO7Sharing20SFAirDropInvocations21FetchEndpointMetadata @end
@implementation AQMetadataSubclass @end
@interface AQMetadataProxy : NSObject
- (void)_forwardStackInvocation:(NSInvocation *)invocation;
@end
@implementation AQMetadataProxy
- (void)forwardInvocation:(NSInvocation *)invocation { forwarded++; lastForwarded = invocation; }
- (void)_forwardStackInvocation:(NSInvocation *)invocation { forwarded++; lastForwarded = invocation; }
@end

static NSInvocation *AQMetadataInvocation(id request, id parameters, id completion) {
    NSString *types = [NSString stringWithFormat:@"v@:@@@@%s@?", @encode(BOOL)];
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:[NSMethodSignature signatureWithObjCTypes:types.UTF8String]];
    invocation.selector = NSSelectorFromString(@"invoke:parametersData:parametersAsyncSequenceContainer:parametersBlocksContainer:sync:completion:");
    [invocation setArgument:&request atIndex:2];
    [invocation setArgument:&parameters atIndex:3];
    id absent = nil;
    [invocation setArgument:&absent atIndex:4];
    [invocation setArgument:&absent atIndex:5];
    BOOL sync = NO;
    [invocation setArgument:&sync atIndex:6];
    [invocation setArgument:&completion atIndex:7];
    if (!completion || [completion isKindOfClass:NSClassFromString(@"NSBlock")]) [invocation retainArguments];
    return invocation;
}

static NSData *AQJSON(id object) {
    return [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingFragmentsAllowed error:NULL];
}

int main(void) { @autoreleasepool {
    assert(!AQInstallEndpointMetadataHook(Nil));
    assert(!AQInstallEndpointMetadataHook(AQMetadataProxy.class));
    Protocol *sequenceProtocol = objc_allocateProtocol("Sharing._SFXPCAsyncSequenceContainerProtocol");
    Protocol *blocksProtocol = objc_allocateProtocol("_SFXPCBlockContainerProtocol");
    assert(sequenceProtocol && blocksProtocol);
    protocol_addMethodDescription(sequenceProtocol, @selector(xpcMakeAsyncIteratorFor:completion:),
        method_getTypeEncoding(class_getInstanceMethod(AQEndpointMetadataContainers.class, @selector(xpcMakeAsyncIteratorFor:completion:))), YES, YES);
    protocol_addMethodDescription(blocksProtocol, @selector(invoke:parametersData:parametersAsyncSequenceContainer:parametersBlocksContainer:sync:completion:),
        method_getTypeEncoding(class_getInstanceMethod(AQEndpointMetadataContainers.class, @selector(invoke:parametersData:parametersAsyncSequenceContainer:parametersBlocksContainer:sync:completion:))), YES, YES);
    objc_registerProtocol(sequenceProtocol); objc_registerProtocol(blocksProtocol);
    assert(AQInstallEndpointMetadataHook(AQMetadataProxy.class));
    IMP installed = class_getMethodImplementation(AQMetadataProxy.class, @selector(forwardInvocation:));
    assert(AQInstallEndpointMetadataHook(AQMetadataProxy.class));
    assert(installed == class_getMethodImplementation(AQMetadataProxy.class, @selector(forwardInvocation:)));
    assert(stackOriginalSlot && *stackOriginalSlot);
    IMP stackOriginal = *stackOriginalSlot;
    *stackOriginalSlot = NULL;
    assert(!AQInstallEndpointMetadataHook(AQMetadataProxy.class));
    *stackOriginalSlot = stackOriginal;
    AQMetadataProxy *proxy = [AQMetadataProxy new];
    id request = [_TtCO7Sharing20SFAirDropInvocations21FetchEndpointMetadata new];
    ownedUUID = NSUUID.UUID;
    NSData *parameters = AQJSON(ownedUUID.UUIDString);
    __block NSUInteger completed = 0;
    __block NSData *response = nil;
    void (^completion)(NSData *, id, id, id) = ^(NSData *data, id sequences, id blocks, id error) {
        completed++; response = data;
        assert(sequences && sequences == blocks && !error);
        assert([sequences conformsToProtocol:sequenceProtocol] && [blocks conformsToProtocol:blocksProtocol]);
    };
    [proxy forwardInvocation:AQMetadataInvocation(request, parameters, completion)];
    assert(completed == 1 && forwarded == 0 && response.length);
    NSDictionary *metadata = [NSJSONSerialization JSONObjectWithData:response options:0 error:NULL];
    assert(metadata.count == 1 && [metadata[@"imageData"] isKindOfClass:NSString.class]);
    NSData *png = [[NSData alloc] initWithBase64EncodedString:metadata[@"imageData"] options:0];
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)png, NULL);
    assert(source && CFEqual(CGImageSourceGetType(source), CFSTR("public.png")));
    CGImageRef decoded = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    assert(decoded && CGImageGetWidth(decoded) == 180 && CGImageGetHeight(decoded) == 180);
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    UInt8 pixels[180 * 180 * 4] = {};
    CGContextRef context = CGBitmapContextCreate(pixels, 180, 180, 8, 180 * 4, color, kCGImageAlphaPremultipliedLast);
    CGContextDrawImage(context, CGRectMake(0, 0, 180, 180), decoded);
    assert(pixels[3] == 0 && pixels[(90 * 180 + 45) * 4 + 3] == 255 &&
           pixels[(90 * 180 + 90) * 4 + 3] == 255 && pixels[(90 * 180 + 90) * 4] < 100);
    CGContextRelease(context); CGColorSpaceRelease(color); CGImageRelease(decoded); CFRelease(source);

    id nonBlock = [NSObject new];
    NSMutableArray *invalid = [NSMutableArray arrayWithArray:@[
        AQMetadataInvocation([NSObject new], parameters, completion),
        AQMetadataInvocation([AQMetadataSubclass new], parameters, completion),
        AQMetadataInvocation(request, AQJSON(NSUUID.UUID.UUIDString), completion),
        AQMetadataInvocation(request, AQJSON(@[]), completion),
        AQMetadataInvocation(request, AQJSON(@{}), completion),
        AQMetadataInvocation(request, AQJSON(@1), completion),
        AQMetadataInvocation(request, AQJSON(NSNull.null), completion),
        AQMetadataInvocation(request, AQJSON(@"not-a-UUID"), completion),
        AQMetadataInvocation(request, [NSData data], completion),
        AQMetadataInvocation(request, [@"invalid JSON" dataUsingEncoding:NSUTF8StringEncoding], completion),
        AQMetadataInvocation(request, [NSMutableData dataWithLength:129], completion),
        AQMetadataInvocation(request, @"not-data", completion),
        AQMetadataInvocation(request, parameters, nil),
        AQMetadataInvocation(request, parameters, nonBlock),
        AQMetadataInvocation(request, parameters, ^(id value) { assert(NO); }),
        AQMetadataInvocation(request, parameters, ^(id a, NSInteger b, id c, id d) { assert(NO); })
    ]];
    NSInvocation *wrongSelector = AQMetadataInvocation(request, parameters, completion);
    wrongSelector.selector = @selector(description);
    [invalid addObject:wrongSelector];
    NSInvocation *wrongSignature = [NSInvocation invocationWithMethodSignature:[NSMethodSignature signatureWithObjCTypes:"v@:@"]];
    wrongSignature.selector = NSSelectorFromString(@"invoke:parametersData:parametersAsyncSequenceContainer:parametersBlocksContainer:sync:completion:");
    [invalid addObject:wrongSignature];
    for (NSInvocation *invocation in invalid) {
        NSUInteger before = forwarded;
        [proxy forwardInvocation:invocation];
        assert(forwarded == before + 1 && lastForwarded == invocation && completed == 1);
    }
    failIcon = YES;
    NSUInteger before = forwarded;
    NSInvocation *failure = AQMetadataInvocation(request, parameters, completion);
    [proxy forwardInvocation:failure];
    assert(forwarded == before + 1 && lastForwarded == failure && completed == 1);
    failIcon = NO;
    unavailable = YES;
    [proxy forwardInvocation:AQMetadataInvocation(request, parameters, completion)];
    assert(forwarded == before + 2 && completed == 1);
    unavailable = NO;
    [proxy _forwardStackInvocation:AQMetadataInvocation(request, parameters, completion)];
    assert(forwarded == before + 2 && completed == 2);
    [proxy _forwardStackInvocation:invalid.firstObject];
    assert(forwarded == before + 3 && lastForwarded == invalid.firstObject && completed == 2);
    AQEndpointMetadataContainers *empty = [AQEndpointMetadataContainers new];
    __block NSUInteger emptyReplies = 0;
    [empty xpcMakeAsyncIteratorFor:NSUUID.UUID completion:^(id iterator, id sequences, id blocks) {
        assert(!iterator && !sequences && !blocks); emptyReplies++;
    }];
    [empty invoke:NSUUID.UUID parametersData:nil parametersAsyncSequenceContainer:nil parametersBlocksContainer:nil sync:NO
        completion:^(id data, id sequences, id blocks, id error) {
            assert(!data && !sequences && !blocks && !error); emptyReplies++;
        }];
    assert(emptyReplies == 2);
    puts("Endpoint metadata: owned UUID PNG, native passthrough, request/block ABI and malformed data PASS");
} return 0; }
