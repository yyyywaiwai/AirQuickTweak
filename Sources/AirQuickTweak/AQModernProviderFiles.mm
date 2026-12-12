#import "AQModernProviderFiles.h"
#import <errno.h>
#import <sys/mount.h>
#import <stdint.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>

// shortcut: 4 GiB per staged transfer and a 64 MiB free-space reserve; make policy configurable when larger shares are required.
@interface AQFolderTransfer : NSObject
+ (NSDictionary<NSString *, NSNumber *> *)stageFolder:(NSURL *)source to:(NSURL *)destination
    maxFiles:(NSInteger)count maxBytes:(int64_t)bytes error:(NSError **)error;
@end

#if AQ_MODERN_PROVIDER_TEST
static uint64_t AQCopyLimitBytes = 4ULL * 1024 * 1024 * 1024;
static uint64_t AQCopyReserveBytes = 64ULL * 1024 * 1024;
static double AQProviderTimeoutSeconds = 30;
static void (^AQCopyStepTestHook)(void);
static NSString *AQTestDirectory;
#else
static const uint64_t AQCopyLimitBytes = 4ULL * 1024 * 1024 * 1024;
static const uint64_t AQCopyReserveBytes = 64ULL * 1024 * 1024;
static const double AQProviderTimeoutSeconds = 30;
#endif

static NSString *AQTemporaryDirectory(void) {
#if AQ_MODERN_PROVIDER_TEST
    if (AQTestDirectory) return AQTestDirectory;
#endif
    return NSTemporaryDirectory();
}

static NSError *AQPosixError(int code) { return [NSError errorWithDomain:NSPOSIXErrorDomain code:code userInfo:nil]; }
static NSError *AQUnsupportedProvider(void) { return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:nil]; }

static NSString *AQPreferredProviderType(NSItemProvider *provider) {
    // URL and text are checked before generic data; a file URL preserves original bytes.
    NSArray<NSString *> *types = @[@"public.file-url", @"public.folder", @"public.image", @"public.movie", @"public.audio",
                                  @"public.vcard", @"com.adobe.pdf", @"public.url", @"public.plain-text", @"public.data"];
    for (NSString *type in types) if ([provider hasItemConformingToTypeIdentifier:type]) return type;
    return nil;
}

// Never log provider identifiers outside this list, error descriptions, or payloads.
static NSString *AQProviderChoiceDiagnostic(NSString *type, BOOL text, BOOL plain, BOOL stringObject) {
    NSArray<NSString *> *allowed = @[@"public.file-url", @"public.folder", @"public.image", @"public.movie", @"public.audio",
                                    @"public.vcard", @"com.adobe.pdf", @"public.url", @"public.plain-text", @"public.data"];
    NSString *fixed = @"none";
    for (NSString *candidate in allowed) if ([candidate isEqual:type]) { fixed = candidate; break; }
    return [NSString stringWithFormat:@"type=%@ text=%d plain=%d stringObject=%d", fixed, text, plain, stringObject];
}
static NSString *AQProviderErrorDiagnostic(NSError *error) {
    NSString *domain = error.domain;
    NSString *category = [domain isEqual:NSCocoaErrorDomain] ? @"cocoa" :
                         [domain isEqual:NSPOSIXErrorDomain] ? @"posix" :
                         [domain isEqual:NSURLErrorDomain] ? @"url" :
                         [domain isEqual:NSItemProviderErrorDomain] ? @"provider" : @"other";
    return [NSString stringWithFormat:@"category=%@ code=%ld", category, (long)error.code];
}

@interface AQExtensionItemData : NSObject
- (id)extensionItems;
@end

NSArray<NSItemProvider *> *AQModernProvidersFromItemData(id itemData) {
    Class expectedClass = NSClassFromString(@"UISUIActivityExtensionItemData");
    SEL selector = @selector(extensionItems);
    if (!expectedClass || ![itemData isKindOfClass:expectedClass] || ![itemData respondsToSelector:selector]) return nil;
    NSMethodSignature *signature = [itemData methodSignatureForSelector:selector];
    if (signature.numberOfArguments != 2 || signature.methodReturnType[0] != '@') return nil;
    id items = [(AQExtensionItemData *)itemData extensionItems];
    if (![items isKindOfClass:NSArray.class] || ![items count]) return nil;
    NSMutableArray<NSItemProvider *> *providers = [NSMutableArray array];
    for (id item in items) {
        if (![item isKindOfClass:NSExtensionItem.class]) return nil;
        id attachments = [item attachments];
        if (![attachments isKindOfClass:NSArray.class] || ![attachments count]) return nil;
        for (id attachment in attachments) {
            if (![attachment isKindOfClass:NSItemProvider.class]) return nil;
            [providers addObject:attachment];
        }
    }
    return [providers copy];
}

@interface AQModernProviderFiles ()
@property (nonatomic, copy) NSArray<NSItemProvider *> *providers;
@property (nonatomic, copy) void (^completion)(NSArray<NSURL *> *, NSString *, NSError *);
@property (nonatomic, strong) NSMutableArray<NSURL *> *files;
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSArray<NSString *> *types;
@property (nonatomic, strong) NSMutableArray<NSURL *> *directories;
@property (nonatomic, strong) NSProgress *progress;
@property (nonatomic) NSUInteger index;
@property (nonatomic) uint64_t copiedBytes;
@property (nonatomic) NSUInteger copiedFiles;
@property (nonatomic) BOOL started;
@property (nonatomic) BOOL terminal;
@property (atomic, getter=isClosed) BOOL closed;
@end

@implementation AQModernProviderFiles
- (instancetype)initWithProviders:(NSArray<NSItemProvider *> *)providers completion:(void (^)(NSArray<NSURL *> *, NSString *, NSError *))completion {
    if ((self = [super init])) {
        _providers = [providers copy]; _completion = [completion copy];
        _files = [NSMutableArray array]; _directories = [NSMutableArray array];
    }
    return self;
}
- (void)removeCopies {
    for (NSURL *directory in self.directories) [[NSFileManager defaultManager] removeItemAtURL:directory error:nil];
    [self.directories removeAllObjects]; [self.files removeAllObjects];
}
- (void)cleanup {
    NSAssert(NSThread.isMainThread, @"main thread required");
    if (!self.terminal) { [self cancel]; return; }
    [self removeCopies];
}
- (void)finish:(NSError *)error {
    if (self.terminal) return;
    if (error) NSLog(@"AirQuick: modern provider error %@", AQProviderErrorDiagnostic(error));
    self.terminal = YES; self.closed = YES; self.progress = nil;
    if (error) [self removeCopies];
    void (^completion)(NSArray<NSURL *> *, NSString *, NSError *) = self.completion;
    self.completion = nil;
    if (completion) completion(error || self.text ? nil : [self.files copy], error ? nil : self.text, error);
}
- (void)cancel {
    NSAssert(NSThread.isMainThread, @"main thread required");
    NSProgress *progress = self.progress;
    if (!self.terminal) [self finish:[NSError errorWithDomain:NSCocoaErrorDomain code:NSUserCancelledError userInfo:nil]];
    else [self removeCopies];
    [progress cancel];
}
- (void)start {
    NSAssert(NSThread.isMainThread, @"main thread required");
    if (self.started || self.terminal) return;
    self.started = YES;
    if (!self.providers.count) { [self finish:[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil]]; return; }
    NSMutableArray<NSString *> *types = [NSMutableArray array];
    for (id provider in self.providers) {
        if (![provider isKindOfClass:NSItemProvider.class]) { [self finish:AQUnsupportedProvider()]; return; }
        NSString *type = AQPreferredProviderType(provider);
        NSLog(@"AirQuick: modern provider %@", AQProviderChoiceDiagnostic(type,
              [provider hasItemConformingToTypeIdentifier:@"public.text"],
              [provider hasItemConformingToTypeIdentifier:@"public.plain-text"],
              [provider canLoadObjectOfClass:NSString.class]));
        if (!type || (self.providers.count > 1 && ([type isEqual:@"public.url"] || [type isEqual:@"public.plain-text"]))) {
            [self finish:AQUnsupportedProvider()]; return;
        }
        [types addObject:type];
    }
    self.types = types;
    __weak AQModernProviderFiles *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(AQProviderTimeoutSeconds * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        AQModernProviderFiles *strongSelf = weakSelf;
        if (!strongSelf || strongSelf.terminal) return;
        NSProgress *progress = strongSelf.progress;
        [strongSelf finish:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil]];
        [progress cancel];
    });
    [self loadNext];
}
- (void)loadNext {
    if (self.index == self.providers.count) { [self finish:nil]; return; }
    if (self.copiedFiles >= 1024) { [self finish:AQPosixError(EFBIG)]; return; }
    id provider = self.providers[self.index];
    if (![provider isKindOfClass:NSItemProvider.class]) { [self finish:[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:nil]]; return; }
    NSString *type = self.types[self.index];
    if (![type isKindOfClass:NSString.class] || !type.length) { [self finish:[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:nil]]; return; }
    NSUInteger index = self.index;
    uint64_t alreadyCopied = self.copiedBytes;
    NSUInteger availableFiles = 1024 - self.copiedFiles;
    __weak AQModernProviderFiles *weakSelf = self;
    NSObject *replyLock = [NSObject new];
    __block BOOL replied = NO;
    void (^copyFile)(id, NSError *) = ^(id item, NSError *error) {
        NSURL *url = [item isKindOfClass:NSURL.class] ? item : nil;
        @synchronized (replyLock) { if (replied) return; replied = YES; }
        AQModernProviderFiles *strongSelf = weakSelf;
        if (!strongSelf || strongSelf.isClosed) return;
        if (!error && [type isEqual:@"public.url"] && !url.isFileURL) {
            NSString *scheme = url.scheme.lowercaseString;
            BOOL valid = url.host.length && ([scheme isEqual:@"https"] || [scheme isEqual:@"http"]);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (strongSelf.terminal || strongSelf.index != index) return;
                if (!valid) { [strongSelf finish:AQUnsupportedProvider()]; return; }
                [strongSelf.files addObject:url]; strongSelf.index++;
                [strongSelf loadNext];
            });
            return;
        }
        BOOL localFile = url.isFileURL && (!url.host.length || [url.host caseInsensitiveCompare:@"localhost"] == NSOrderedSame);
        BOOL scoped = localFile && [url startAccessingSecurityScopedResource];
        int source = -1;
        NSError *openingError = error;
        struct stat initial = {};
        if (!openingError && !localFile) openingError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:nil];
        if (!openingError) {
            source = open(url.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
            if (source < 0) openingError = AQPosixError(errno);
            else if (fstat(source, &initial) != 0) openingError = AQPosixError(errno);
            else if (S_ISDIR(initial.st_mode) && ([type isEqual:@"public.file-url"] || [type isEqual:@"public.folder"])) {
                // The provider can remove the tree when this callback returns.
                close(source);
                NSURL *batch = [NSURL fileURLWithPath:[AQTemporaryDirectory() stringByAppendingPathComponent:[@"AirQuick-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
                NSURL *target = [batch URLByAppendingPathComponent:url.lastPathComponent isDirectory:YES];
                BOOL owned = mkdir(batch.fileSystemRepresentation, 0700) == 0;
                NSDictionary *stats = nil;
                if (!owned) openingError = AQPosixError(errno);
                else stats = [AQFolderTransfer stageFolder:url to:target maxFiles:availableFiles maxBytes:AQCopyLimitBytes - alreadyCopied error:&openingError];
                if (scoped) [url stopAccessingSecurityScopedResource];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (strongSelf.terminal || strongSelf.index != index || !stats) {
                        if (owned) [NSFileManager.defaultManager removeItemAtURL:batch error:nil];
                        if (!strongSelf.terminal && strongSelf.index == index) [strongSelf finish:openingError ?: AQUnsupportedProvider()];
                        return;
                    }
                    [strongSelf.directories addObject:batch];
                    [strongSelf.files addObject:target];
                    strongSelf.copiedBytes += [stats[@"size"] unsignedLongLongValue];
                    strongSelf.copiedFiles += [stats[@"count"] unsignedIntegerValue];
                    strongSelf.index++;
                    [strongSelf loadNext];
                });
                return;
            }
            else if (!S_ISREG(initial.st_mode) || initial.st_size < 0) openingError = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnsupportedSchemeError userInfo:nil];
            else if (alreadyCopied > AQCopyLimitBytes || (uint64_t)initial.st_size > AQCopyLimitBytes - alreadyCopied) openingError = AQPosixError(EFBIG);
        }
        NSString *name = url.lastPathComponent;
        if (!name.length || [name isEqual:@"."] || [name isEqual:@".."]) name = @"item";
        // The fd is opened before the provider returns, so unlinking its temporary URL does not invalidate the fd.
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSURL *directory = nil, *copy = nil;
            NSError *copyError = openingError;
            uint64_t copied = 0;
            int destination = -1;
            if (!copyError && strongSelf.isClosed) copyError = AQPosixError(ECANCELED);
            if (!copyError) {
                NSURL *candidate = [NSURL fileURLWithPath:[AQTemporaryDirectory() stringByAppendingPathComponent:[@"AirQuick-" stringByAppendingString:NSUUID.UUID.UUIDString]] isDirectory:YES];
                if (mkdir(candidate.fileSystemRepresentation, 0700) != 0) copyError = AQPosixError(errno);
                else {
                    directory = candidate;
                    copy = [directory URLByAppendingPathComponent:name isDirectory:NO];
                    destination = open(copy.fileSystemRepresentation, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
                    if (destination < 0) copyError = AQPosixError(errno);
                }
            }
            struct statfs space;
            if (!copyError && fstatfs(destination, &space) != 0) copyError = AQPosixError(errno);
            if (!copyError) {
                uint64_t blocks = space.f_bavail, size = space.f_bsize;
                uint64_t available = size && blocks > UINT64_MAX / size ? UINT64_MAX : blocks * size;
                if (available < AQCopyReserveBytes || (uint64_t)initial.st_size > available - AQCopyReserveBytes) copyError = AQPosixError(ENOSPC);
            }
            uint8_t buffer[64 * 1024];
            while (!copyError) {
                if (strongSelf.isClosed) { copyError = AQPosixError(ECANCELED); break; }
                ssize_t n = read(source, buffer, sizeof(buffer));
                if (n < 0) { if (errno == EINTR) continue; copyError = AQPosixError(errno); break; }
                if (!n) break;
                if ((uint64_t)n > AQCopyLimitBytes - alreadyCopied - copied) { copyError = AQPosixError(EFBIG); break; }
                if (fstatfs(destination, &space) != 0) { copyError = AQPosixError(errno); break; }
                uint64_t blocks = space.f_bavail, size = space.f_bsize;
                uint64_t available = size && blocks > UINT64_MAX / size ? UINT64_MAX : blocks * size;
                if (available < AQCopyReserveBytes || (uint64_t)n > available - AQCopyReserveBytes) { copyError = AQPosixError(ENOSPC); break; }
#if AQ_MODERN_PROVIDER_TEST
                if (AQCopyStepTestHook) AQCopyStepTestHook();
#endif
                size_t written = 0;
                while (written < (size_t)n) {
                    if (strongSelf.isClosed) { copyError = AQPosixError(ECANCELED); break; }
                    ssize_t count = write(destination, buffer + written, (size_t)n - written);
                    if (count < 0) { if (errno == EINTR) continue; copyError = AQPosixError(errno); break; }
                    if (!count) { copyError = AQPosixError(EIO); break; }
                    written += (size_t)count;
                }
                copied += written;
            }
            struct stat finalInfo;
            if (!copyError && fstat(source, &finalInfo) != 0) copyError = AQPosixError(errno);
            if (!copyError && (finalInfo.st_size != initial.st_size || copied != (uint64_t)initial.st_size || finalInfo.st_mtimespec.tv_sec != initial.st_mtimespec.tv_sec || finalInfo.st_mtimespec.tv_nsec != initial.st_mtimespec.tv_nsec)) copyError = AQPosixError(ESTALE);
            if (source >= 0) close(source);
            if (destination >= 0 && close(destination) != 0 && !copyError) copyError = AQPosixError(errno);
            if (scoped) [url stopAccessingSecurityScopedResource];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (strongSelf.terminal || strongSelf.index != index) {
                    if (directory) [[NSFileManager defaultManager] removeItemAtURL:directory error:nil];
                    return;
                }
                strongSelf.progress = nil;
                if (copyError || !copy) {
                    if (directory) [[NSFileManager defaultManager] removeItemAtURL:directory error:nil];
                    [strongSelf finish:copyError ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil]];
                    return;
                }
                [strongSelf.directories addObject:directory]; [strongSelf.files addObject:copy];
                strongSelf.copiedBytes += copied;
                strongSelf.copiedFiles++;
                strongSelf.index++;
                [strongSelf loadNext];
            });
        });
    };
    NSProgress *progress = nil;
    if ([type isEqualToString:@"public.file-url"] || [type isEqualToString:@"public.url"]) {
        // The file representation of a URL is serialized URL text, not the target file.
        progress = [provider loadObjectOfClass:NSURL.class completionHandler:^(id<NSItemProviderReading> item, NSError *error) { copyFile(item, error); }];
    } else if ([type isEqualToString:@"public.plain-text"]) {
        // The iOS 17 Safari provider returned NSItemProvider error -1200 to loadObjectOfClass:.
        // shortcut: loadItem has no NSProgress; cancellation/timeout discards its late reply.
        [provider loadItemForTypeIdentifier:type options:nil completionHandler:(NSItemProviderCompletionHandler)^(NSString *item, NSError *error) {
            @synchronized (replyLock) { if (replied) return; replied = YES; }
            NSString *text = [item isKindOfClass:NSString.class] ? (NSString *)item : nil;
            if (error || !text) NSLog(@"AirQuick: modern provider text object=%@", text ? @"string" : (item ? @"other" : @"nil"));
            NSData *encoded = text.length <= 4ULL * 1024 * 1024 ? [text dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:NO] : nil;
            BOOL valid = text.length && encoded.length && encoded.length <= 4ULL * 1024 * 1024;
            dispatch_async(dispatch_get_main_queue(), ^{
                AQModernProviderFiles *strongSelf = weakSelf;
                if (!strongSelf || strongSelf.terminal || strongSelf.index != index) return;
                if (error || !valid) { [strongSelf finish:error ?: AQUnsupportedProvider()]; return; }
                strongSelf.text = [text copy]; strongSelf.index++;
                [strongSelf loadNext];
            });
        }];
    } else {
        progress = [provider loadFileRepresentationForTypeIdentifier:type completionHandler:^(NSURL *url, NSError *error) { copyFile(url, error); }];
    }
    self.progress = progress;
}
- (void)dealloc {
    // Caller normally cleans up after its transfer; this is a final fallback.
    for (NSURL *directory in _directories) [[NSFileManager defaultManager] removeItemAtURL:directory error:nil];
}
@end
