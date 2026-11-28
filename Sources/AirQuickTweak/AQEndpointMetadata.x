#import "AQEndpointMetadata.h"
#import "AQDeviceIcon.h"
#import "AQModernDiscovery.h"
#import "AQHookSignature.h"
#import <ImageIO/ImageIO.h>

@interface AQMetadataDistantObject : NSObject
- (void)_forwardStackInvocation:(NSInvocation *)invocation;
@end


static BOOL AQMetadataCompletionMatches(id completion, NSUInteger arguments) {
    Class blockClass = NSClassFromString(@"NSBlock");
    if (!blockClass || ![completion isKindOfClass:blockClass]) return NO;
    struct BlockLayout { void *isa; int flags; int reserved; void *invoke; void *descriptor; };
    struct BlockLayout *block = (__bridge struct BlockLayout *)completion;
    if (!(block->flags & (1 << 30))) return NO;
    uintptr_t cursor = (uintptr_t)block->descriptor + 2 * sizeof(uintptr_t);
    if (block->flags & (1 << 25)) cursor += 2 * sizeof(uintptr_t);
    const char *types = *(const char **)cursor;
    NSMethodSignature *signature = types ? [NSMethodSignature signatureWithObjCTypes:types] : nil;
    if (!signature || strcmp(signature.methodReturnType, @encode(void)) || signature.numberOfArguments != arguments + 1) return NO;
    for (NSUInteger i = 1; i <= arguments; i++) {
        const char *type = [signature getArgumentTypeAtIndex:i];
        if (type[0] != '@' || type[1] == '?') return NO;
    }
    return YES;
}

@interface AQEndpointMetadataContainers : NSObject
@end
@implementation AQEndpointMetadataContainers
- (void)xpcMakeAsyncIteratorFor:(id)identifier completion:(void (^)(id, id, id))completion {
    if (AQMetadataCompletionMatches(completion, 3)) completion(nil, nil, nil);
}
- (void)invoke:(id)identifier parametersData:(id)data parametersAsyncSequenceContainer:(id)sequences
    parametersBlocksContainer:(id)blocks sync:(BOOL)sync completion:(void (^)(id, id, id, id))completion {
    if (AQMetadataCompletionMatches(completion, 4)) completion(nil, nil, nil, nil);
}
@end

static BOOL AQMetadataContainerProtocolMatches(Protocol *protocol, SEL selector) {
    struct objc_method_description method = protocol_getMethodDescription(protocol, selector, YES, YES);
    Method implementation = class_getInstanceMethod(AQEndpointMetadataContainers.class, selector);
    return method.types && implementation && !strcmp(method.types, method_getTypeEncoding(implementation));
}

static BOOL AQPrepareEndpointMetadataContainers(void) {
    Protocol *sequences = NSProtocolFromString(@"Sharing._SFXPCAsyncSequenceContainerProtocol");
    Protocol *blocks = NSProtocolFromString(@"_SFXPCBlockContainerProtocol");
    if (!AQMetadataContainerProtocolMatches(sequences, @selector(xpcMakeAsyncIteratorFor:completion:)) ||
        !AQMetadataContainerProtocolMatches(blocks, @selector(invoke:parametersData:parametersAsyncSequenceContainer:parametersBlocksContainer:sync:completion:))) return NO;
    class_addProtocol(AQEndpointMetadataContainers.class, sequences);
    class_addProtocol(AQEndpointMetadataContainers.class, blocks);
    return class_conformsToProtocol(AQEndpointMetadataContainers.class, sequences) && class_conformsToProtocol(AQEndpointMetadataContainers.class, blocks);
}

static BOOL AQHandleEndpointMetadata(NSInvocation *invocation) {
    SEL selector = NSSelectorFromString(@"invoke:parametersData:parametersAsyncSequenceContainer:parametersBlocksContainer:sync:completion:");
    if (![invocation isKindOfClass:NSInvocation.class] || invocation.selector != selector) return NO;
    NSMethodSignature *signature = invocation.methodSignature;
    if (signature.numberOfArguments != 8 || strcmp(signature.methodReturnType, @encode(void))) return NO;
    for (NSUInteger i = 2; i < 6; i++) {
        const char *type = [signature getArgumentTypeAtIndex:i];
        if (type[0] != '@' || type[1] == '?') return NO;
    }
    if (strcmp([signature getArgumentTypeAtIndex:6], @encode(BOOL)) ||
        strcmp([signature getArgumentTypeAtIndex:7], "@?")) return NO;
    __unsafe_unretained id request = nil, parameters = nil, completion = nil;
    [invocation getArgument:&request atIndex:2];
    [invocation getArgument:&parameters atIndex:3];
    [invocation getArgument:&completion atIndex:7];
    Class requestClass = NSClassFromString(@"_TtCO7Sharing20SFAirDropInvocations21FetchEndpointMetadata");
    if (!requestClass || [request class] != requestClass || ![parameters isKindOfClass:NSData.class] ||
        ![parameters length] || [parameters length] > 128 || !AQMetadataCompletionMatches(completion, 4)) return NO;
    id value = [NSJSONSerialization JSONObjectWithData:parameters options:NSJSONReadingFragmentsAllowed error:NULL];
    if (![value isKindOfClass:NSString.class] || [value length] != 36) return NO;
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:value];
    NSString *deviceID = nil;
    if (!uuid || !AQModernLookupUUID(uuid, &deviceID) || !deviceID.length) return NO;
    CGImageRef icon = AQCreateDeviceIcon();
    if (!icon) return NO;
    NSMutableData *png = [NSMutableData data];
    CGImageDestinationRef destination = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)png, CFSTR("public.png"), 1, NULL);
    BOOL encoded = NO;
    if (destination) {
        CGImageDestinationAddImage(destination, icon, NULL);
        encoded = CGImageDestinationFinalize(destination);
        CFRelease(destination);
    }
    CGImageRelease(icon);
    NSData *response = encoded ? [NSJSONSerialization dataWithJSONObject:@{@"imageData": [png base64EncodedStringWithOptions:0]} options:0 error:NULL] : nil;
    if (!response) return NO;
    // Data-only metadata has no container references, but SFXPC requires nonnil decoding contexts.
    AQEndpointMetadataContainers *containers = [AQEndpointMetadataContainers new];
    ((void (^)(NSData *, id, id, id))completion)(response, containers, containers, nil);
    return YES;
}

%group AQEndpointMetadataForward
%hook AQMetadataDistantObject
- (void)forwardInvocation:(NSInvocation *)invocation {
    if (!AQHandleEndpointMetadata(invocation)) %orig;
}
static BOOL AQMetadataForwardReady(void) {
    return &%orig != NULL;
}
%end
%end

%group AQEndpointMetadataStack
%hook AQMetadataDistantObject
- (void)_forwardStackInvocation:(NSInvocation *)invocation {
    if (!AQHandleEndpointMetadata(invocation)) %orig;
}
static BOOL AQMetadataStackReady(void) {
    return &%orig != NULL;
}
%end
%end

static BOOL AQInstallEndpointMetadataHook(Class cls) {
    const char *arguments[] = {"@"};
    SEL stack = NSSelectorFromString(@"_forwardStackInvocation:");
    BOOL hasStack = class_getInstanceMethod(cls, stack) != NULL;
    if (AQMetadataForwardReady()) return !hasStack || AQMetadataStackReady();
    if (!AQMethodMatches(cls, @selector(forwardInvocation:), arguments, 1)) return NO;
    if (hasStack && !AQMethodMatches(cls, stack, arguments, 1)) return NO;
    if (!AQPrepareEndpointMetadataContainers()) return NO;
    %init(AQEndpointMetadataForward, AQMetadataDistantObject = cls);
    if (hasStack) {
        %init(AQEndpointMetadataStack, AQMetadataDistantObject = cls);
    }
    return AQMetadataForwardReady() && (!hasStack || AQMetadataStackReady());
}

BOOL AQInstallEndpointMetadata(void) {
    return AQInstallEndpointMetadataHook(NSClassFromString(@"_NSXPCDistantObject"));
}
