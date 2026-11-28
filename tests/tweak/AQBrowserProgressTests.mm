#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wreturn-type"
#define main AQBrowserExistingTestMain
#import "AQBrowserTests.mm"
#undef main
#pragma clang diagnostic pop

static NSUInteger progressPublished, progressUnpublished, progressCancelled;
static NSString *progressBundle, *progressSession, *progressPerson, *cancelledID;
@implementation AQNearbyBridge (AQProgressTestCancellation)
- (BOOL)cancelOutgoingTransfer:(NSString *)identifier { progressCancelled++; cancelledID = [identifier copy]; return YES; }
@end
static long long progressState;
static unsigned int progressInitiator;

@implementation NSProgress (AQTestAirDropProgress)
- (instancetype)sf_initWithAppBundle:(NSString *)bundle sessionID:(NSString *)session andPersonRealName:(NSString *)name {
    progressBundle = [bundle copy]; progressSession = [session copy]; progressPerson = [name copy];
    return [self initWithParent:nil userInfo:@{}];
}
- (void)setSf_transferState:(long long)state { progressState = state; }
- (void)setSf_initiator:(unsigned int)initiator { progressInitiator = initiator; }
- (void)_publish { progressPublished++; }
- (void)_unpublish { progressUnpublished++; }
@end

static void AQProgressEvent(NSString *identifier, NSString *status, id value) {
    NSMutableDictionary *event = [@{@"direction": @"outgoing", @"id": identifier, @"state": status} mutableCopy];
    if (value) event[@"progress"] = value;
    [NSNotificationCenter.defaultCenter postNotificationName:@"AQTransferChanged" object:nil userInfo:event];
}

int main(void) { @autoreleasepool {
    AQTestPrepareBrowserHooks();
    SEL selector = @selector(startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:);
    Method method = class_getInstanceMethod(AQNodeGateFixture.class, selector);
    NSCAssert(class_addMethod(SFAirDropNode.class, selector, method_getImplementation(method), method_getTypeEncoding(method)), @"send fixture");
    NSString *originalName = NSProcessInfo.processInfo.processName;
    NSProcessInfo.processInfo.processName = @"AirDrop"; AQInstallBrowser(); NSProcessInfo.processInfo.processName = originalName;
    AQBrowser *browser = [SFAirDropBrowser new];
    AQBrowserStart(browser, NULL);
    AQBrowserDevices = @[@{@"id": @"peer", @"name": @"Phone"}]; AQUpdateBrowser(browser);
    AQBrowserNode *node = browser.people.firstObject;
    NSURL *url = [NSURL URLWithString:@"https://example.org"];
    AQNodeSend(node, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    AQNodeState *state = objc_getAssociatedObject(node, &AQNodeStateKey);
    NSString *identifier = state.transferID;
    NSProgress *progress = state.progress;
    NSCAssert(progress && progressPublished == 1 && [progressBundle isEqual:@"app.bundle"] &&
              [progressSession isEqual:@"session-id"] && [progressPerson isEqual:@"Phone"] &&
              progressInitiator == 1 && progressState == 0 && progress.totalUnitCount == 10000, @"publisher identity and initial state");
    AQProgressEvent(identifier, @"waiting", nil); NSCAssert(progressState == 2, @"waiting state");
    AQProgressEvent(identifier, @"sending", @0.37); NSCAssert(progressState == 3 && progress.completedUnitCount == 3700, @"fraction and started state");
    AQProgressEvent(@"wrong-id", @"sending", @0.9); NSCAssert(progress.completedUnitCount == 3700, @"other transfer ignored");
    AQProgressEvent(identifier, @"sending", @(NAN)); NSCAssert(progress.completedUnitCount == 3700, @"non-finite progress ignored");
    AQProgressEvent(identifier, @"sending", @2); NSCAssert(progress.completedUnitCount == 10000, @"fraction clamped");
    AQProgressEvent(identifier, @"finished", nil); NSCAssert(progressState == 6 && !state.transferID, @"finished before teardown");
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    NSCAssert(!state.progress && progressUnpublished == 1 && !progress.cancellationHandler, @"terminal publisher released");

    AQBrowserDevices = @[@{@"id": @"peer", @"name": @"Phone"}, @{@"id": @"other", @"name": @"Phone"}]; AQUpdateBrowser(browser);
    NSUInteger publishedBefore = progressPublished;
    AQNodeSend(node, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    NSCAssert(!state.progress && progressPublished == publishedBefore, @"same-name peers never publish an ambiguous progress");
    identifier = state.transferID; AQProgressEvent(identifier, @"cancelled", nil);
    AQBrowserDevices = @[@{@"id": @"peer", @"name": @"Phone"}]; AQUpdateBrowser(browser);
    AQNodeSend(node, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    NSCAssert(state.progress != nil, @"new publisher after collision clears");
    AQBrowserDevices = @[@{@"id": @"peer", @"name": @"Phone"}, @{@"id": @"other", @"name": @"Phone"}]; AQUpdateBrowser(browser);
    NSCAssert(!state.progress && progressUnpublished == 2, @"new collision unpublishes before UI update");
    identifier = state.transferID; AQProgressEvent(identifier, @"failed", nil);
    AQBrowserDevices = @[@{@"id": @"peer", @"name": @"Phone"}]; AQUpdateBrowser(browser);
    AQNodeSend(node, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    progress = state.progress; NSCAssert(progress, @"publisher restored after previous transfer");
    [progress cancel];
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    AQNodeCancel(node, NULL); AQNodeCancel(node, NULL);
    NSCAssert(state.cancelRequested && progressCancelled == 1 && [cancelledID isEqual:state.transferID], @"progress and node cancel call the bridge only once");
    identifier = state.transferID; AQProgressEvent(identifier, @"cancelled", nil);
    NSCAssert(progressState == 4, @"cancelled state");
    AQNodeSend(node, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    NSProgress *next = state.progress;
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    NSCAssert(next && state.progress == next, @"old deferred teardown cannot remove the next publisher");
    AQBrowser *secondBrowser = [SFAirDropBrowser new]; AQBrowserStart(secondBrowser, NULL); AQUpdateBrowser(secondBrowser);
    AQBrowserNode *sameName = secondBrowser.people.firstObject;
    AQNodeSend(sameName, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    AQNodeState *otherState = objc_getAssociatedObject(sameName, &AQNodeStateKey);
    NSCAssert(!otherState.progress && state.progress == next, @"duplicate category and realName across browsers is not published");
    AQProgressEvent(otherState.transferID, @"failed", nil); AQBrowserStop(secondBrowser, NULL);
    identifier = state.transferID; AQProgressEvent(identifier, @"failed", nil);
    NSCAssert(progressState == 5, @"failed state");
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    AQNodeSend(node, NULL, @"app.bundle", @"session-id", @[url], nil, NULL, NO);
    progress = state.progress; AQBrowserStop(browser, NULL);
    NSCAssert(!state.progress && !progress.cancellationHandler, @"browser stop unpublishes without retaining a cancellation handler");
    NSLog(@"AQBrowserProgress tests passed");
} }
