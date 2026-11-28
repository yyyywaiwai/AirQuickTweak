#define AQ_DECORATION_FIXTURE_MOCK 1
#import "../../Sources/AirQuickTweak/AQModernDecoration.mm"
#import <assert.h>

@interface AQTestController : NSObject
@property(nonatomic, strong) NSArray *childViewControllers;
@property(nonatomic, weak) id parentViewController;
@end
@implementation AQTestController @end

int main(int argc, const char **argv) { @autoreleasepool {
    assert(argc == 2); setenv("AQ_DECORATION_MOCK_LIBRARY", argv[1], 1);
    void *library = dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL); assert(library);
    void *(*make)(void) = (void *(*)(void))dlsym(library, "aq_fixture_picker");
    bool (*verify)(void *) = (bool (*)(void *))dlsym(library, "aq_fixture_verify");
    assert(make && verify);
    void *raw = make(); id picker = (__bridge id)raw;
    AQTestController *root = [AQTestController new];
    [picker setValue:root forKey:@"parentViewController"]; root.childViewControllers = @[picker];
    NSUUID *uuid = [[NSUUID alloc] initWithUUIDString:@"00112233-4455-6677-8899-AABBCCDDEEFF"];
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationPreparing, 0, nil, nil));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationSending, 0.25, nil, nil));
    assert(AQModernRenderDecoration(root, [NSUUID UUID], AQModernDecorationSending, 0.99, nil, nil));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationSent, 1, nil, nil));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationCancelled, 0, nil, nil));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationFailed, 0, @"", nil));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationFailed, 0, @"転送できませんでした", @"診断用"));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationFailed, 0, @"Transfer failed with a long message", nil));
    assert(AQModernRenderDecoration(root, uuid, AQModernDecorationWaiting, 0, nil, @"診断用"));
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationSending, NAN, nil, nil));
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationSending, -0.1, nil, nil));
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationSending, 1.1, nil, nil));
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationFailed, 0, nil, nil));
    assert(!AQModernRenderDecoration(root, uuid, (AQModernDecorationState)99, 0, nil, nil));
    root.childViewControllers = @[];
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationWaiting, 0, nil, nil));
    root.childViewControllers = @[picker, picker];
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationWaiting, 0, nil, nil));
    void *raw2 = make(); id other = (__bridge id)raw2;
    [other setValue:root forKey:@"parentViewController"]; root.childViewControllers = @[picker, other];
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationWaiting, 0, nil, nil));
    assert(!verify(raw2));
    root.childViewControllers = @[picker]; [picker setValue:nil forKey:@"parentViewController"];
    assert(!AQModernRenderDecoration(root, uuid, AQModernDecorationWaiting, 0, nil, nil));
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL backgroundResult = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0), ^{
        backgroundResult = AQModernRenderDecoration(root, uuid, AQModernDecorationWaiting, 0, nil, nil);
        dispatch_semaphore_signal(done);
    });
    assert(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) == 0 && !backgroundResult);
    assert(verify(raw));
    puts("PASS resilient Swift decoration, UUID, state, progress, picker guards");
} return 0; }
