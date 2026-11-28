#import "AQNativeNodeFixture.h"

@interface AQNativeFixture : NSObject
@property(nonatomic, strong) id node;
@end
@implementation AQNativeFixture
- (CGImageRef)displayIcon { return AQFixtureDisplayIcon(self); }
- (void)setDisplayIcon:(CGImageRef)image { AQFixtureSetDisplayIcon(self, image); }
- (NSUInteger)hash { return AQFixtureNativeHash(self.node); }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:AQNativeFixture.class] && self.node == [other node]; }
@end
@interface AQWrongSetterFixture : NSObject @end
@implementation AQWrongSetterFixture
- (void)setNode:(NSUInteger)value {}
- (id)node { return nil; }
@end
@interface AQWrongGetterFixture : NSObject @end
@implementation AQWrongGetterFixture
- (void)setNode:(id)value {}
- (NSUInteger)node { return 0; }
@end
@interface AQFailedAllocationFixture : AQNativeFixture @end
@implementation AQFailedAllocationFixture
+ (instancetype)new { return nil; }
@end
@interface AQDiscardingSetterFixture : AQNativeFixture @end
@implementation AQDiscardingSetterFixture
- (void)setNode:(id)value {}
@end
@interface AQNoIconFixture : NSObject
@property(nonatomic, strong) id node;
@end
@implementation AQNoIconFixture @end
@interface AQBadIconFixture : AQNoIconFixture @end
@implementation AQBadIconFixture
- (id)displayIcon { NSCAssert(NO, @"incompatible getter must not be called"); return nil; }
- (void)setDisplayIcon:(id)image { NSCAssert(NO, @"incompatible setter must not be called"); }
@end
@interface AQBadIconGetterFixture : AQNoIconFixture @end
@implementation AQBadIconGetterFixture
- (id)displayIcon { NSCAssert(NO, @"incompatible getter must not be called"); return nil; }
- (void)setDisplayIcon:(CGImageRef)image { NSCAssert(NO, @"unchecked getter must not reach setter"); }
@end

int main() { @autoreleasepool {
    NSUUID *uuid = NSUUID.UUID;
    NSCAssert(!AQCreateNativeNode(Nil, uuid) && !AQCreateNativeNode(NSObject.class, uuid) &&
              !AQCreateNativeNode(AQWrongSetterFixture.class, uuid) && !AQCreateNativeNode(AQWrongGetterFixture.class, uuid) &&
              !AQCreateNativeNode(AQNativeFixture.class, (id)@"not-a-UUID") && AQFixtureCreateCalls == 0,
              @"missing selectors and incompatible argument/result ABI fail before creation");
    NSCAssert(!AQCreateNativeNode(AQFailedAllocationFixture.class, uuid) && AQFixtureCreateCalls == 0, @"allocation failure publishes no node");
    const char *missingSymbols[] = {"SFNodeCreate", "SFNodeGetTypeID"};
    for (const char *symbol : missingSymbols) {
        AQFixtureMissingSymbol = symbol;
        NSCAssert(!AQCreateNativeNode(AQNativeFixture.class, uuid), @"either missing native function fails closed");
    }
    AQFixtureMissingSymbol = NULL; AQFixtureZeroType = YES;
    NSCAssert(!AQCreateNativeNode(AQNativeFixture.class, uuid) && AQFixtureCreateCalls == 0, @"invalid native type registration fails before creation");
    AQFixtureZeroType = NO; AQFixtureCreateFailure = YES;
    NSCAssert(!AQCreateNativeNode(AQNativeFixture.class, uuid), @"native creation failure publishes no node");
    AQFixtureCreateFailure = NO; AQFixtureWrongType = YES;
    NSCAssert(!AQCreateNativeNode(AQNativeFixture.class, uuid), @"unexpected CF type is rejected and released");
    AQFixtureWrongType = NO;
    NSCAssert(!AQCreateNativeNode(AQDiscardingSetterFixture.class, uuid), @"setter must store the created backing");
    for (Class cls in @[AQNoIconFixture.class, AQBadIconFixture.class, AQBadIconGetterFixture.class]) {
        NSCAssert(AQCreateNativeNode(cls, NSUUID.UUID), @"absent or incompatible optional icon API preserves discovery");
    }
    BOOL trapped = NO;
    @try { (void)[[AQNativeFixture new] hash]; } @catch (NSException *exception) { trapped = YES; }
    NSCAssert(trapped, @"fixture does not hide the native NULL hash failure with NSObject hash");
    __weak id retained;
    @autoreleasepool {
        AQNativeFixture *first = AQCreateNativeNode(AQNativeFixture.class, uuid);
        AQNativeFixture *second = AQCreateNativeNode(AQNativeFixture.class, NSUUID.UUID);
        retained = first.node;
        NSCAssert(first && second && retained && AQFixtureLastBacking == second.node, @"setNode retains after CFCreate reference is released");
        CGImageRef icon = AQFixtureDisplayIcon(first);
        NSCAssert(icon && CFGetTypeID(icon) == CGImageGetTypeID() && CGImageGetWidth(icon) == 180 && CGImageGetHeight(icon) == 180,
                  @"fallback icon remains valid after the factory releases its create reference");
        NSCAssert(CGImageGetBitsPerPixel(icon) == 32 && CGImageGetAlphaInfo(icon) == kCGImageAlphaPremultipliedLast, @"RGBA icon");
        CFDataRef pixels = CGDataProviderCopyData(CGImageGetDataProvider(icon));
        const UInt8 *bytes = CFDataGetBytePtr(pixels);
        size_t stride = CGImageGetBytesPerRow(icon);
        NSCAssert(bytes[3] == 0 && bytes[90 * stride + 45 * 4 + 3] == 255 &&
                  bytes[90 * stride + 90 * 4 + 3] == 255 && bytes[90 * stride + 90 * 4] < 100,
                  @"transparent corners, opaque circle and visible colored device screen");
        CFRelease(pixels);
        AQEnsureNativeNodeIcon(first);
        NSCAssert(AQFixtureDisplayIcon(first) == icon, @"an existing native icon is not replaced");
        NSMutableSet *selected = [NSMutableSet setWithArray:@[first, second]];
        NSCAssert(selected.count == 2 && [selected containsObject:first] && ![first isEqual:second] && ![second isEqual:first], @"two backing identities survive the native selected-nodes set");
    }
    NSCAssert(!retained, @"backing releases with the last node owner");
    NSLog(@"AQNativeNode tests passed");
} }
