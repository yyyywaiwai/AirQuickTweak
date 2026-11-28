#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#define AQ_INTEGRATED_REAL_BRIDGE 1
#define main AQExistingReceivingTestsMain
#import "../AQReceiving/main.mm"
#undef main
#define AQ_LIFECYCLE_TEST 1
#import "AQLifecycle.inc"

// This fixture exercises transport lifecycle; the timeout hook has its own fixture.
BOOL AQReadEveryoneTimeoutPreference(void) { return NO; }
void AQSetEveryoneTimeoutDisabled(BOOL disabled) { assert(!disabled); }

@interface AQP2PLifecycleFixture : NSObject
+ (id)bridge;
+ (NSInteger)starts;
+ (NSInteger)stops;
+ (NSInteger)refreshes;
+ (NSInteger)cancels;
+ (NSInteger)responses;
+ (void)consent:(NSString *)identifier;
+ (BOOL)begin:(NSString *)identifier;
+ (void)finish:(NSString *)identifier;
@end
static void swizzleBridge(void) {
    Class cls = NSClassFromString(@"AQNearbyBridge"); assert(cls);
    Method method = class_getClassMethod(cls, @selector(shared)); assert(method);
    method_setImplementation(method, imp_implementationWithBlock(^id(id ignored) { return [AQP2PLifecycleFixture bridge]; }));
}
int main(void) { @autoreleasepool {
    states = [NSMutableArray array]; infos = [NSMutableArray array]; claims = [NSMutableDictionary dictionary];
    TestManager *server = [TestManager new]; AQReceivingTestSetServer(server); swizzleBridge();
    AQApplyMode(@"Everyone", YES); flush(); assert([AQP2PLifecycleFixture starts] == 1);
    AQApplyMode(@"Everyone", YES); flush(); assert([AQP2PLifecycleFixture refreshes] == 1);
    [AQP2PLifecycleFixture consent:@"cancel-first"]; flush();
    AQReceivingTestRespond(latestNativeID, YES, nil); flush(); assert([AQP2PLifecycleFixture responses] == 1);
    AQApplyMode(@"Off", YES); flush();
    assert([AQP2PLifecycleFixture stops] == 1 && [AQP2PLifecycleFixture cancels] == 1);
    AQRefreshReceivingIdentity(); flush(); assert([AQP2PLifecycleFixture refreshes] == 1);
    assert(![AQP2PLifecycleFixture begin:@"cancel-first"]);
    AQApplyMode(@"Everyone", YES); flush();
    [AQP2PLifecycleFixture consent:@"publish-first"]; flush();
    NSString *native = [latestNativeID copy]; AQReceivingTestRespond(native, YES, nil); flush();
    assert([AQP2PLifecycleFixture responses] == 2 && [AQP2PLifecycleFixture begin:@"publish-first"]);
    AQApplyMode(@"Off", YES); flush();
    assert([AQP2PLifecycleFixture stops] == 2 && [AQP2PLifecycleFixture cancels] == 1);
    assert(!AQReceivingTestServerCancel(native));
    NSUInteger before = states.count;
    [AQP2PLifecycleFixture finish:@"publish-first"]; flush();
    assert(states.count == before + 1 && [states.lastObject integerValue] == 5);
    assert(AQReceivingTestServerCancel(native));
    AQApplyMode(@"Everyone", YES); flush();
    before = states.count;
    [AQP2PLifecycleFixture consent:@"restart"]; flush();
    assert(states.count == before + 1); // no duplicate observer
    AQApplyMode(@"Off", YES); flush();
    puts("AQLifecycle -> real Swift Bridge -> AQReceiving Everyone/Off PASS");
} }
