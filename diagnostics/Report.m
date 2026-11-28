#import "Report.h"
#import <CoreFoundation/CoreFoundation.h>
#import <fcntl.h>
#import <sys/stat.h>
#import <unistd.h>
#import <errno.h>
#import <stdlib.h>

static NSString * const AQDirectory = @"/var/mobile/Library/Logs/AirQuickDiagnostics";
static const NSUInteger AQStatusLimit = 16 * 1024, AQLogLimit = 8 * 1024 * 1024;
#ifdef AQ_REPORT_TEST
static NSString *testDirectory, *testTemporaryRoot;
static uid_t testOwner;
void AQReportTestConfigure(NSString *directory, NSString *temporaryRoot, uid_t owner) {
    testDirectory = [directory copy]; testTemporaryRoot = [temporaryRoot copy]; testOwner = owner;
}
#endif

static uid_t AQOwner(void) {
#ifdef AQ_REPORT_TEST
    return testOwner;
#else
    return 0;
#endif
}

static int AQOpenDirectory(void) {
    NSString *path = AQDirectory;
#ifdef AQ_REPORT_TEST
    if (testDirectory) path = testDirectory;
#endif
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st;
    if (fd < 0) return -1;
    if (fstat(fd, &st) || !S_ISDIR(st.st_mode) || st.st_uid != AQOwner() || (st.st_mode & 0022)) { close(fd); return -1; }
    return fd;
}

static NSData *AQReadFile(int directory, const char *name, NSUInteger limit) {
    int fd = openat(directory, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK);
    if (fd < 0) return nil;
    struct stat before, after;
    if (fstat(fd, &before) || !S_ISREG(before.st_mode) || before.st_uid != AQOwner() || before.st_nlink != 1 ||
        (before.st_mode & 0022) || before.st_size < 0 || (uint64_t)before.st_size > limit) { close(fd); return nil; }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)before.st_size];
    NSUInteger used = 0;
    while (used < data.length) {
        ssize_t n = read(fd, (char *)data.mutableBytes + used, data.length - used);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { close(fd); return nil; }
        used += (NSUInteger)n;
    }
    char extra;
    ssize_t n;
    do { n = read(fd, &extra, 1); } while (n < 0 && errno == EINTR);
    BOOL valid = n == 0 && fstat(fd, &after) == 0 && before.st_dev == after.st_dev && before.st_ino == after.st_ino &&
        before.st_size == after.st_size && before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec &&
        before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec && before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec &&
        before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec;
    close(fd);
    return valid ? data : nil;
}

static BOOL AQPattern(NSString *s, NSString *pattern) {
    if (![s isKindOfClass:NSString.class]) return NO;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:[@"\\A(?:" stringByAppendingFormat:@"%@)\\z", pattern] options:0 error:nil];
    return [regex firstMatchInString:s options:0 range:NSMakeRange(0, s.length)] != nil;
}

static NSDictionary *AQStatusFromDirectory(int directory) {
    NSData *data = AQReadFile(directory, "status.json", AQStatusLimit);
    if (!data) return nil;
    id raw = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![raw isKindOfClass:NSDictionary.class]) return nil;
    NSString *state = raw[@"state"], *session = raw[@"session"], *reason = raw[@"reason"], *updated = raw[@"updatedAt"];
    NSSet *states = [NSSet setWithArray:@[@"idle", @"running", @"stopped", @"error"]];
    NSSet *reasons = [NSSet setWithArray:@[@"idle", @"starting", @"streaming", @"requested", @"time_limit", @"size_limit", @"directory_error", @"status_error", @"log_open_error", @"stream_unavailable", @"stream_error", @"stream_create_error", @"stream_not_started", @"stream_stopped", @"event_error", @"encode_error", @"queue_overflow", @"io_error", @"no_events", @"terminated"]];
    if (![state isKindOfClass:NSString.class] || ![states containsObject:state] ||
        ![reason isKindOfClass:NSString.class] || ![reasons containsObject:reason] ||
        !AQPattern(session, @"(?:none|[0-9a-f]{32})") ||
        !AQPattern(updated, @"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z")) return nil;
    NSMutableDictionary *clean = [@{@"state": state, @"session": session, @"reason": reason, @"updatedAt": updated} mutableCopy];
    for (NSString *key in @[@"eventsSaved", @"bytes", @"diagnostic", @"ble", @"bluetooth", @"airquick"]) {
        id value = raw[key];
        if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID() ||
            CFNumberIsFloatType((__bridge CFNumberRef)value) || [value compare:@0] == NSOrderedAscending ||
            [value compare:@(LLONG_MAX)] == NSOrderedDescending) return nil;
        clean[key] = value;
    }
    return clean;
}

NSDictionary *AQReadDiagnosticStatus(void) {
    int directory = AQOpenDirectory();
    if (directory < 0) return nil;
    NSDictionary *status = AQStatusFromDirectory(directory);
    close(directory);
    return status;
}

static NSError *AQError(NSString *message) {
    return [NSError errorWithDomain:@"AirQuickDiagnosticsReport" code:1 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static NSURL *AQWriteExport(NSData *data, NSError **error) {
    NSString *root = NSTemporaryDirectory();
#ifdef AQ_REPORT_TEST
    if (testTemporaryRoot) root = testTemporaryRoot;
#endif
    NSString *path = [root stringByAppendingPathComponent:@"AirQuickDiagnosticsExports"];
    if (mkdir(path.fileSystemRepresentation, 0700) < 0 && errno != EEXIST) { if (error) *error = AQError(@"共有ファイルの保存先を作成できません。"); return nil; }
    int directory = open(path.fileSystemRepresentation, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st;
    if (directory < 0 || fstat(directory, &st) || !S_ISDIR(st.st_mode) || st.st_uid != geteuid() || (st.st_mode & 0077)) {
        if (directory >= 0) close(directory);
        if (error) *error = AQError(@"共有ファイルの保存先を確認できません。"); return nil;
    }
    NSString *template = [path stringByAppendingPathComponent:@"airquick-XXXXXX.jsonl"];
    char *name = strdup(template.fileSystemRepresentation);
    if (!name) { close(directory); if (error) *error = AQError(@"共有ファイルを作成できません。"); return nil; }
    int fd = mkstemps(name, 6);
    struct stat entry;
    const char *base = strrchr(name, '/');
    base = base ? base + 1 : name;
    BOOL ok = fd >= 0 && fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == geteuid() && st.st_nlink == 1 && (st.st_mode & 0077) == 0 &&
        fstatat(directory, base, &entry, AT_SYMLINK_NOFOLLOW) == 0 && S_ISREG(entry.st_mode) && st.st_dev == entry.st_dev && st.st_ino == entry.st_ino;
    NSUInteger offset = 0;
    while (ok && offset < data.length) {
        ssize_t n = write(fd, (const char *)data.bytes + offset, data.length - offset);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { ok = NO; break; }
        offset += (NSUInteger)n;
    }
    if (fd >= 0 && close(fd) < 0) ok = NO;
    if (!ok) { if (fd >= 0 && fstatat(directory, base, &entry, AT_SYMLINK_NOFOLLOW) == 0 && st.st_dev == entry.st_dev && st.st_ino == entry.st_ino) unlinkat(directory, base, 0); free(name); close(directory); if (error) *error = AQError(@"共有ファイルの書き込みに失敗しました。"); return nil; }
    NSURL *url = [NSURL fileURLWithFileSystemRepresentation:name isDirectory:NO relativeToURL:nil];
    free(name); close(directory);
    return url;
}

NSURL *AQExportDiagnosticReport(NSError **error) {
    if (error) *error = nil;
    int directory = AQOpenDirectory();
    NSDictionary *status = directory < 0 ? nil : AQStatusFromDirectory(directory);
    if (!status) { if (directory >= 0) close(directory); if (error) *error = AQError(@"診断状態を読み取れません。"); return nil; }
    if (![@[@"stopped", @"error"] containsObject:status[@"state"]]) {
        close(directory); if (error) *error = AQError(@"収集停止後に共有してください。"); return nil;
    }
    NSData *log = AQReadFile(directory, "current.jsonl", AQLogLimit);
    NSString *reportError = log ? nil : @"log_unavailable";
    NSMutableData *output = [NSMutableData data];
    if (log) {
        const unsigned char *bytes = log.bytes;
        NSUInteger first = 0;
        while (first < log.length && bytes[first] != '\n') first++;
        id header = first < log.length ? [NSJSONSerialization JSONObjectWithData:[log subdataWithRange:NSMakeRange(0, first)] options:0 error:nil] : nil;
        BOOL valid = [header isKindOfClass:NSDictionary.class] && [header[@"source"] isEqual:@"status"] && [header[@"event"] isEqual:@"start"] &&
            [header[@"session"] isKindOfClass:NSString.class] && [header[@"session"] isEqual:status[@"session"]] && ![status[@"session"] isEqual:@"none"];
        if (valid) {
            NSUInteger end = log.length;
            while (end > 0 && bytes[end - 1] != '\n') end--;
            [output appendBytes:bytes length:end];
        } else reportError = @"session_mismatch_or_invalid_header";
    }
    NSDictionary *after = AQStatusFromDirectory(directory);
    close(directory);
    if (!after || ![after[@"session"] isEqual:status[@"session"]] || ![after[@"state"] isEqual:status[@"state"]]) {
        if (error) *error = AQError(@"診断状態が変わりました。収集停止後に再度お試しください。"); return nil;
    }
    NSMutableDictionary *footer = [status mutableCopy];
    footer[@"source"] = @"export"; footer[@"event"] = @"status";
    if (reportError) footer[@"reportError"] = reportError;
    NSData *json = [NSJSONSerialization dataWithJSONObject:footer options:0 error:nil];
    if (!json) { if (error) *error = AQError(@"診断状態を保存できません。"); return nil; }
    [output appendData:json]; [output appendBytes:"\n" length:1];
    return AQWriteExport(output, error);
}
