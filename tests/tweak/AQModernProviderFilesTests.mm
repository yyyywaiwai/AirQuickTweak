#define AQ_MODERN_PROVIDER_TEST 1
#import "../../Sources/AirQuickTweak/AQModernProviderFiles.mm"

@interface UISUIActivityExtensionItemData : NSObject
@property (nonatomic, strong) id extensionItems;
@end
@implementation UISUIActivityExtensionItemData @end

@interface TestProvider : NSItemProvider
@property (nonatomic, copy) void (^reply)(NSURL *, NSError *);
@property (nonatomic, strong) NSProgress *task;
@end
@implementation TestProvider
- (NSArray<NSString *> *)registeredTypeIdentifiers { return @[@"public.data"]; }
- (BOOL)hasItemConformingToTypeIdentifier:(NSString *)identifier { return [self.registeredTypeIdentifiers containsObject:identifier]; }
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)identifier completionHandler:(void (^)(NSURL *, NSError *))completionHandler {
    NSCAssert([identifier isEqual:@"public.data"], @"type");
    self.reply = completionHandler; self.task = [NSProgress progressWithTotalUnitCount:1]; return self.task;
}
@end
@interface TestURLProvider : TestProvider
@property (nonatomic, copy) void (^objectReply)(id<NSItemProviderReading>, NSError *);
@end
@implementation TestURLProvider
- (NSArray<NSString *> *)registeredTypeIdentifiers { return @[@"public.file-url", @"public.url"]; }
- (NSProgress *)loadObjectOfClass:(Class<NSItemProviderReading>)aClass completionHandler:(void (^)(__kindof id<NSItemProviderReading> _Nullable, NSError * _Nullable))completionHandler {
    NSCAssert(aClass == NSURL.class, @"URL decoding selected"); self.objectReply = completionHandler;
    self.task = [NSProgress progressWithTotalUnitCount:1]; return self.task;
}
@end

@interface TestSemanticProvider : TestProvider
@property (nonatomic, copy) NSArray<NSString *> *testTypes;
@property (nonatomic, copy) NSString *requestedType;
@property (nonatomic, copy) void (^objectReply)(id<NSItemProviderReading>, NSError *);
@property (nonatomic, copy) NSItemProviderCompletionHandler itemReply;
@end
@implementation TestSemanticProvider
- (NSArray<NSString *> *)registeredTypeIdentifiers { return self.testTypes; }
- (NSProgress *)loadFileRepresentationForTypeIdentifier:(NSString *)identifier completionHandler:(void (^)(NSURL *, NSError *))completionHandler {
    self.requestedType = identifier; self.reply = completionHandler;
    self.task = [NSProgress progressWithTotalUnitCount:1]; return self.task;
}
- (NSProgress *)loadObjectOfClass:(Class<NSItemProviderReading>)aClass completionHandler:(void (^)(__kindof id<NSItemProviderReading> _Nullable, NSError * _Nullable))completionHandler {
    NSCAssert(aClass == NSURL.class, @"URL typed object");
    self.objectReply = completionHandler; self.task = [NSProgress progressWithTotalUnitCount:1]; return self.task;
}
- (void)loadItemForTypeIdentifier:(NSString *)identifier options:(NSDictionary *)options completionHandler:(NSItemProviderCompletionHandler)completionHandler {
    NSCAssert([identifier isEqual:@"public.plain-text"] && !options, @"typed plain-text coercion request");
    self.itemReply = completionHandler;
}
@end

// Background file staging can outlive a fixed sleep on a busy host.
static void drain(BOOL (^ready)(void) = nil) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:ready ? 3 : 0.05];
    do {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    } while (until.timeIntervalSinceNow > 0 && (!ready || !ready()));
    NSCAssert(!ready || ready(), @"asynchronous provider work finished before deadline");
}
int main() { @autoreleasepool {
    NSString *privateValue = @"secret-user-text-filename-custom-UTI";
    NSString *choiceLog = AQProviderChoiceDiagnostic(privateValue, YES, NO, YES);
    NSError *privateError = [NSError errorWithDomain:privateValue code:42 userInfo:@{NSLocalizedDescriptionKey: privateValue}];
    NSString *errorLog = AQProviderErrorDiagnostic(privateError);
    NSCAssert([choiceLog isEqual:@"type=none text=1 plain=0 stringObject=1"] &&
              [errorLog isEqual:@"category=other code=42"] &&
              [choiceLog rangeOfString:privateValue].location == NSNotFound &&
              [errorLog rangeOfString:privateValue].location == NSNotFound, @"diagnostics contain only fixed labels and numeric values");
    NSCAssert([AQProviderErrorDiagnostic([NSError errorWithDomain:NSItemProviderErrorDomain code:-1000 userInfo:nil])
               isEqual:@"category=provider code=-1000"], @"provider errors use fixed category");
    NSFileManager *fm = NSFileManager.defaultManager;
    AQTestDirectory = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSCAssert([fm createDirectoryAtPath:AQTestDirectory withIntermediateDirectories:NO attributes:nil error:nil], @"test sandbox");
    NSURL *source = [NSURL fileURLWithPath:[AQTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    [@"fixture" writeToURL:source atomically:YES encoding:NSUTF8StringEncoding error:nil];
    TestProvider *p = [TestProvider new], *q = [TestProvider new];
    UISUIActivityExtensionItemData *data = [UISUIActivityExtensionItemData new];
    NSExtensionItem *item = [NSExtensionItem new]; item.attachments = @[p, q]; data.extensionItems = @[item];
    NSCAssert(([AQModernProvidersFromItemData(data) isEqual:@[p, q]]), @"all providers in order");
    data.extensionItems = @[[NSObject new]]; NSCAssert(!AQModernProvidersFromItemData(data), @"invalid item rejected");
    data.extensionItems = @[]; NSCAssert(!AQModernProvidersFromItemData(data) && !AQModernProvidersFromItemData([NSObject new]), @"empty or unrelated data rejected");
    item.attachments = (id)@[@"not a provider"]; data.extensionItems = @[item];
    NSCAssert(!AQModernProvidersFromItemData(data), @"invalid provider rejected");
    __block NSArray<NSURL *> *result; __block NSError *reported; __block NSUInteger calls = 0;
    AQModernProviderFiles *load = [[AQModernProviderFiles alloc] initWithProviders:@[p, q] completion:^(NSArray *files, NSString *text, NSError *error) {
        NSCAssert(NSThread.isMainThread, @"main queue"); calls++; result = files; reported = error;
    }];
    [load start]; [load start];
    NSCAssert(p.reply && !q.reply, @"one provider at a time");
    p.reply(source, nil); drain(^{ return q.reply != nil; }); NSCAssert(q.reply && calls == 0, @"sequential processing");
    q.reply(source, nil); [fm removeItemAtURL:source error:nil]; drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && !reported && result.count == 2 && ![result[0] isEqual:source] && ![result[0] isEqual:result[1]], @"distinct copies");
    NSCAssert([[NSString stringWithContentsOfURL:result[0] encoding:NSUTF8StringEncoding error:nil] isEqual:@"fixture"], @"copy persists after provider source disappears");
    NSURL *copied = result[0]; [load cleanup]; NSCAssert(![fm fileExistsAtPath:copied.path], @"cleanup");
    p.reply(source, nil); drain(); NSCAssert(calls == 1, @"duplicate ignored");

    TestProvider *pending = [TestProvider new]; calls = 0; result = nil; reported = nil;
    AQModernProviderFiles *cancelled = [[AQModernProviderFiles alloc] initWithProviders:@[pending] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; result = files; reported = error; }];
    [cancelled start]; [cancelled cancel];
    NSCAssert(calls == 1 && !result && reported.code == NSUserCancelledError && pending.task.cancelled, @"cancel is terminal");
    [@"late" writeToURL:source atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSSet *before = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    pending.reply(source, nil); drain(); NSCAssert(calls == 1, @"late callback ignored");
    NSSet *after = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    NSCAssert([before isEqualToSet:after], @"late copy cleaned");
    [fm removeItemAtURL:source error:nil];

    calls = 0; reported = nil;
    AQModernProviderFiles *empty = [[AQModernProviderFiles alloc] initWithProviders:@[] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [empty start]; NSCAssert(calls == 1 && reported, @"empty rejected");
    TestProvider *bad = [TestProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *failed = [[AQModernProviderFiles alloc] initWithProviders:@[bad] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [failed start]; bad.reply([NSURL fileURLWithPath:@"/tmp"], nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && reported, @"directory rejected");
    NSURL *link = [NSURL fileURLWithPath:[AQTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    [fm createSymbolicLinkAtURL:link withDestinationURL:[NSURL fileURLWithPath:@"/etc/hosts"] error:nil];
    TestProvider *symbolic = [TestProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *rejected = [[AQModernProviderFiles alloc] initWithProviders:@[symbolic] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [rejected start]; symbolic.reply(link, nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && reported, @"symlink rejected without following it");
    [fm removeItemAtURL:link error:nil];

    [@"first" writeToURL:source atomically:YES encoding:NSUTF8StringEncoding error:nil];
    TestProvider *copiedPending = [TestProvider new]; calls = 0; reported = nil;
    NSSet *beforeCancelCopy = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    AQModernProviderFiles *cancelCopy = [[AQModernProviderFiles alloc] initWithProviders:@[copiedPending] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [cancelCopy start]; copiedPending.reply(source, nil); [cancelCopy cancel];
    drain(^{ return [[NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]] isEqualToSet:beforeCancelCopy]; });
    NSSet *afterCancelCopy = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    NSCAssert(calls == 1 && reported.code == NSUserCancelledError && [beforeCancelCopy isEqualToSet:afterCancelCopy], @"cancel after copy before delivery removes staged copy");
    TestProvider *first = [TestProvider new], *second = [TestProvider new]; calls = 0; reported = nil;
    NSSet *beforeFailure = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    AQModernProviderFiles *partial = [[AQModernProviderFiles alloc] initWithProviders:@[first, second] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [partial start]; first.reply(source, nil); drain(^{ return second.reply != nil; });
    second.reply(nil, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil]); drain(^{ return calls == 1; });
    NSSet *afterFailure = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    NSCAssert(calls == 1 && reported && [beforeFailure isEqualToSet:afterFailure], @"partial copies removed on failure");
    [fm removeItemAtURL:source error:nil];

    AQProviderTimeoutSeconds = 0.02;
    TestProvider *never = [TestProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *timeout = [[AQModernProviderFiles alloc] initWithProviders:@[never] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [timeout start]; drain();
    NSCAssert(calls == 1 && reported.code == NSURLErrorTimedOut && never.task.cancelled, @"bounded timeout cancels provider");
    never.reply(nil, nil); drain(); NSCAssert(calls == 1, @"late callback after timeout ignored");
    AQProviderTimeoutSeconds = 30;

    [@"oversized" writeToURL:source atomically:YES encoding:NSUTF8StringEncoding error:nil];
    TestProvider *large = [TestProvider new]; calls = 0; reported = nil;
    AQCopyLimitBytes = 3;
    AQModernProviderFiles *limited = [[AQModernProviderFiles alloc] initWithProviders:@[large] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [limited start]; large.reply(source, nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && reported.code == EFBIG, @"aggregate byte limit enforced");
    AQCopyLimitBytes = 12;
    TestProvider *partA = [TestProvider new], *partB = [TestProvider new]; calls = 0; reported = nil;
    NSSet *beforeLimit = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    AQModernProviderFiles *total = [[AQModernProviderFiles alloc] initWithProviders:@[partA, partB] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [total start]; partA.reply(source, nil); drain(^{ return partB.reply != nil; }); NSCAssert(partB.reply != nil, @"first item below limit");
    partB.reply(source, nil); drain(^{ return calls == 1; });
    NSSet *afterLimit = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    NSCAssert(calls == 1 && reported.code == EFBIG && [beforeLimit isEqualToSet:afterLimit], @"aggregate limit removes earlier copies");
    AQCopyLimitBytes = 4ULL * 1024 * 1024 * 1024;
    TestProvider *space = [TestProvider new]; calls = 0; reported = nil;
    AQCopyReserveBytes = UINT64_MAX;
    NSSet *beforeSpace = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    AQModernProviderFiles *noSpace = [[AQModernProviderFiles alloc] initWithProviders:@[space] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [noSpace start]; space.reply(source, nil); drain(^{ return calls == 1; });
    NSSet *afterSpace = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    NSCAssert(calls == 1 && reported.code == ENOSPC && [beforeSpace isEqualToSet:afterSpace], @"reserve enforced and partial staging removed");
    AQCopyReserveBytes = 64ULL * 1024 * 1024;

    dispatch_semaphore_t entered = dispatch_semaphore_create(0), releaseCopy = dispatch_semaphore_create(0), exited = dispatch_semaphore_create(0);
    AQCopyStepTestHook = ^{ dispatch_semaphore_signal(entered); dispatch_semaphore_wait(releaseCopy, DISPATCH_TIME_FOREVER); dispatch_semaphore_signal(exited); };
    TestProvider *copying = [TestProvider new]; calls = 0; reported = nil;
    NSSet *beforeCopy = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    AQModernProviderFiles *interrupt = [[AQModernProviderFiles alloc] initWithProviders:@[copying] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [interrupt start]; copying.reply(source, nil);
    NSCAssert(dispatch_semaphore_wait(entered, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0, @"copy began off main");
    [interrupt cancel]; NSCAssert(calls == 1 && reported.code == NSUserCancelledError, @"cancel during copy");
    dispatch_semaphore_signal(releaseCopy);
    NSCAssert(dispatch_semaphore_wait(exited, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)) == 0, @"copy resumed");
    drain(^{ return [[NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]] isEqualToSet:beforeCopy]; }); AQCopyStepTestHook = nil;
    NSSet *afterCopy = [NSSet setWithArray:[fm contentsOfDirectoryAtPath:AQTemporaryDirectory() error:nil]];
    NSCAssert(calls == 1 && [beforeCopy isEqualToSet:afterCopy], @"cancelled copy cleaned with no second completion");
    [fm removeItemAtURL:source error:nil];
    NSURL *folder = [NSURL fileURLWithPath:[AQTemporaryDirectory() stringByAppendingPathComponent:@"Album (2024)"] isDirectory:YES];
    NSURL *disc = [folder URLByAppendingPathComponent:@"CD1" isDirectory:YES];
    NSCAssert([fm createDirectoryAtURL:disc withIntermediateDirectories:YES attributes:nil error:nil], @"folder fixture");
    [@"track" writeToURL:[disc URLByAppendingPathComponent:@"same.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    TestURLProvider *folderProvider = [TestURLProvider new];
    calls = 0; result = nil; reported = nil;
    AQModernProviderFiles *folderLoad = [[AQModernProviderFiles alloc] initWithProviders:@[folderProvider] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; result = files; reported = error; }];
    [folderLoad start]; folderProvider.objectReply(folder, nil); [fm removeItemAtURL:folder error:nil];
    drain(^{ return calls == 1; });
    NSCAssert(!reported && result.count == 1 && [result[0] hasDirectoryPath] && [[result[0] lastPathComponent] isEqual:@"Album (2024)"], @"folder retained");
    NSURL *track = [result[0] URLByAppendingPathComponent:@"CD1/same.txt"];
    NSCAssert([[NSString stringWithContentsOfURL:track encoding:NSUTF8StringEncoding error:nil] isEqual:@"track"], @"nested file");
    [folderLoad cleanup]; NSCAssert(![fm fileExistsAtPath:track.path], @"folder cleanup");
    NSURL *realURL = [NSURL fileURLWithPath:[AQTemporaryDirectory() stringByAppendingPathComponent:@"actual-provider.txt"]];
    NSCAssert([@"actual provider" writeToURL:realURL atomically:YES encoding:NSUTF8StringEncoding error:nil], @"actual provider source");
    NSItemProvider *real = [[NSItemProvider alloc] initWithContentsOfURL:realURL];
    NSCAssert(real.registeredTypeIdentifiers.count > 0, @"actual provider registered type");
    calls = 0; result = nil; reported = nil;
    AQModernProviderFiles *actual = [[AQModernProviderFiles alloc] initWithProviders:@[real] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; result = files; reported = error; }];
    [actual start];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!calls && deadline.timeIntervalSinceNow > 0) drain();
    NSCAssert(calls == 1 && !reported && result.count == 1 && [[NSString stringWithContentsOfURL:result[0] encoding:NSUTF8StringEncoding error:nil] isEqual:@"actual provider"], @"real host NSItemProvider text file");
    [actual cleanup];
    NSData *bytes = [[@"012345678901234567890123456789012345678901234567890" dataUsingEncoding:NSUTF8StringEncoding] copy];
    NSCAssert(bytes.length == 51 && [bytes writeToURL:realURL atomically:YES], @"51-byte URL fixture");
    NSItemProvider *urlProvider = [[NSItemProvider alloc] initWithObject:realURL];
    NSCAssert([urlProvider.registeredTypeIdentifiers.firstObject isEqual:@"public.file-url"], @"actual URL provider first type");
    calls = 0; result = nil; reported = nil;
    AQModernProviderFiles *actualURL = [[AQModernProviderFiles alloc] initWithProviders:@[urlProvider] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; result = files; reported = error; }];
    [actualURL start]; deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!calls && deadline.timeIntervalSinceNow > 0) drain();
    NSCAssert(calls == 1 && !reported && result.count == 1 && [[NSData dataWithContentsOfURL:result[0]] isEqualToData:bytes], @"URL provider copies original bytes, not serialized URL");
    [actualURL cleanup];
    __block NSString *resultText;
    NSItemProvider *realText = [[NSItemProvider alloc] initWithObject:@"日本語 🐈"];
    calls = 0; result = nil; resultText = nil; reported = nil;
    AQModernProviderFiles *actualText = [[AQModernProviderFiles alloc] initWithProviders:@[realText] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; result = urls; resultText = text; reported = error; }];
    [actualText start]; deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!calls && deadline.timeIntervalSinceNow > 0) drain();
    NSCAssert(calls == 1 && !reported && !result && [resultText isEqual:@"日本語 🐈"], @"real text provider returns Unicode, not a file");
    NSURL *remoteURL = [NSURL URLWithString:@"https://example.invalid/path?q=1"];
    NSItemProvider *realLink = [[NSItemProvider alloc] initWithObject:remoteURL];
    calls = 0; result = nil; resultText = nil; reported = nil;
    AQModernProviderFiles *actualLink = [[AQModernProviderFiles alloc] initWithProviders:@[realLink] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; result = urls; resultText = text; reported = error; }];
    [actualLink start]; deadline = [NSDate dateWithTimeIntervalSinceNow:3];
    while (!calls && deadline.timeIntervalSinceNow > 0) drain();
    NSCAssert(calls == 1 && !reported && !resultText && result.count == 1 && [result.firstObject isEqual:remoteURL], @"real URL object returns single HTTP URL");

    TestSemanticProvider *semantic = [TestSemanticProvider new];
    semantic.testTypes = @[@"unknown.unsupported", @"public.image", @"public.data"];
    calls = 0; result = nil; reported = nil;
    AQModernProviderFiles *image = [[AQModernProviderFiles alloc] initWithProviders:@[semantic] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; result = urls; reported = error; }];
    [image start]; NSCAssert([semantic.requestedType isEqual:@"public.image"], @"unsupported first type is skipped for image");
    semantic.reply(realURL, nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && !reported && result.count == 1 && [[NSData dataWithContentsOfURL:result[0]] isEqualToData:bytes], @"image fallback preserves bytes");
    [image cleanup];
    semantic = [TestSemanticProvider new]; semantic.testTypes = @[@"unknown.unsupported", @"public.vcard", @"public.plain-text", @"public.data"];
    calls = 0; result = nil; reported = nil;
    AQModernProviderFiles *contact = [[AQModernProviderFiles alloc] initWithProviders:@[semantic] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; result = urls; reported = error; }];
    [contact start]; NSCAssert([semantic.requestedType isEqual:@"public.vcard"], @"vCard preserved as a file ahead of text");
    semantic.reply(realURL, nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && !reported && result.count == 1 && [[NSData dataWithContentsOfURL:result[0]] isEqualToData:bytes], @"vCard fallback preserves bytes");
    [contact cleanup];
    TestSemanticProvider *textProvider = [TestSemanticProvider new]; textProvider.testTypes = @[@"public.plain-text", @"public.data"];
    TestProvider *mixedFile = [TestProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *mixed = [[AQModernProviderFiles alloc] initWithProviders:@[mixedFile, textProvider] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [mixed start]; NSCAssert(calls == 1 && reported && !mixedFile.reply && !textProvider.itemReply, @"mixed semantic text rejected before loading any provider");
    TestSemanticProvider *linkProvider = [TestSemanticProvider new]; linkProvider.testTypes = @[@"public.url", @"public.data"];
    calls = 0; reported = nil;
    AQModernProviderFiles *mixedLink = [[AQModernProviderFiles alloc] initWithProviders:@[linkProvider, mixedFile] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [mixedLink start]; NSCAssert(calls == 1 && reported && !mixedFile.reply && !linkProvider.objectReply, @"mixed URL rejected before loading");
    calls = 0; reported = nil;
    AQModernProviderFiles *invalidLink = [[AQModernProviderFiles alloc] initWithProviders:@[linkProvider] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [invalidLink start]; linkProvider.objectReply((id)[NSURL URLWithString:@"ftp://example.invalid/file"], nil); drain();
    NSCAssert(calls == 1 && reported, @"non HTTP URL rejected");
    textProvider = [TestSemanticProvider new]; textProvider.testTypes = @[@"public.plain-text"];
    calls = 0; reported = nil;
    AQModernProviderFiles *emptyText = [[AQModernProviderFiles alloc] initWithProviders:@[textProvider] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [emptyText start]; textProvider.itemReply((id)@"", nil); drain();
    NSCAssert(calls == 1 && reported, @"empty text rejected");
    textProvider = [TestSemanticProvider new]; textProvider.testTypes = @[@"public.plain-text", @"public.data"];
    calls = 0; reported = nil;
    AQModernProviderFiles *hugeText = [[AQModernProviderFiles alloc] initWithProviders:@[textProvider] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [hugeText start]; NSMutableString *huge = [NSMutableString stringWithCapacity:4 * 1024 * 1024 + 1];
    for (NSUInteger i = 0; i < 4 * 1024 + 1; i++) [huge appendString:[@"x" stringByPaddingToLength:1024 withString:@"x" startingAtIndex:0]];
    textProvider.itemReply((id)huge, nil); drain(); NSCAssert(calls == 1 && reported, @"text over 4 MiB rejected");
    textProvider = [TestSemanticProvider new]; textProvider.testTypes = @[@"public.plain-text"];
    calls = 0; reported = nil;
    AQModernProviderFiles *lateText = [[AQModernProviderFiles alloc] initWithProviders:@[textProvider] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [lateText start]; [lateText cancel]; textProvider.itemReply((id)@"late", nil); drain();
    NSCAssert(calls == 1 && reported.code == NSUserCancelledError, @"late typed text ignored after cancel");
    textProvider = [TestSemanticProvider new]; textProvider.testTypes = @[@"public.plain-text"];
    calls = 0; reported = nil; AQProviderTimeoutSeconds = 0.02;
    AQModernProviderFiles *timeoutText = [[AQModernProviderFiles alloc] initWithProviders:@[textProvider] completion:^(NSArray *urls, NSString *text, NSError *error) { calls++; reported = error; }];
    [timeoutText start]; drain();
    NSCAssert(calls == 1 && reported.code == NSURLErrorTimedOut && !textProvider.task, @"text timeout without NSProgress");
    textProvider.itemReply((id)@"late", nil); textProvider.itemReply((id)@"duplicate", nil); drain();
    NSCAssert(calls == 1, @"late and duplicate coercion replies do not complete twice");
    AQProviderTimeoutSeconds = 30;
    TestURLProvider *badURL = [TestURLProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *rejectURL = [[AQModernProviderFiles alloc] initWithProviders:@[badURL] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [rejectURL start]; badURL.objectReply((id)[NSURL URLWithString:@"https://example.invalid/path"], nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && reported, @"non-file URL rejected");
    TestURLProvider *remoteFile = [TestURLProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *rejectRemote = [[AQModernProviderFiles alloc] initWithProviders:@[remoteFile] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [rejectRemote start]; remoteFile.objectReply((id)[NSURL URLWithString:@"file://remote-host/etc/hosts"], nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && reported, @"nonlocal file authority rejected");
    TestURLProvider *badObject = [TestURLProvider new]; calls = 0; reported = nil;
    AQModernProviderFiles *rejectObject = [[AQModernProviderFiles alloc] initWithProviders:@[badObject] completion:^(NSArray *files, NSString *text, NSError *error) { calls++; reported = error; }];
    [rejectObject start]; badObject.objectReply((id)@"not a URL", nil); drain(^{ return calls == 1; });
    NSCAssert(calls == 1 && reported, @"unexpected provider object rejected");
    [fm removeItemAtURL:realURL error:nil];
    [fm removeItemAtPath:AQTestDirectory error:nil]; AQTestDirectory = nil;
    NSLog(@"AQModernProviderFiles tests passed");
} }
