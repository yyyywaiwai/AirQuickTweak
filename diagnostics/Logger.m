#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <notify.h>
#import <signal.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <grp.h>
#import <errno.h>
#import <stdatomic.h>
#import "Filter.h"
#import "Report.h"

#ifdef AQ_LOGGER_TEST
static uid_t AQTestUID;
static BOOL AQTestForceNoSPI;
#define AQ_OWNER AQTestUID
#define AQ_WRITE AQTestWrite
#else
#define AQ_OWNER 0
#define AQ_WRITE write
#endif

// SPI declarations adapted from LLDB ActivityStreamSPI.h (Apache-2.0 WITH LLVM-exception):
// https://github.com/llvm-mirror/lldb/blob/master/tools/debugserver/source/MacOSX/DarwinLog/ActivityStreamSPI.h
// The entry stays opaque; LoggingSupport constructs its own event object.
typedef struct os_activity_stream_s *AQStream;
typedef struct os_activity_stream_entry_s *AQEntry;
typedef bool (^AQStreamBlock)(AQEntry, int);
typedef void (^AQStreamEventBlock)(AQStream, uint32_t);
typedef AQStream (*AQStreamCreate)(pid_t, uint32_t, AQStreamBlock);
typedef void (*AQStreamAction)(AQStream);
typedef void (*AQStreamSetEvent)(AQStream, AQStreamEventBlock);

@protocol AQActivityEvent <NSObject>
+ (instancetype)activityEventFromStreamEntry:(AQEntry)entry;
@property(nonatomic, copy, readonly) NSString *process;
@property(nonatomic, copy, readonly) NSString *eventMessage;
@property(nonatomic, readonly) int processID;
@end

static const NSUInteger AQMaxBytes = 8 * 1024 * 1024;
static const NSUInteger AQEndReserve = 1024;
static dispatch_queue_t queue;
static dispatch_semaphore_t pendingRecords;
static atomic_bool overflowReported;
static int directory = -1, logFD = -1;
static gid_t mobileGID;
static AQStream stream;
static AQStreamCreate streamCreate;
static AQStreamAction streamResume, streamCancel;
static AQStreamSetEvent streamSetEvent;
static Class<AQActivityEvent> eventClass;
static NSUInteger generation, bytesWritten, eventsSaved;
static NSUInteger diagnosticCount, bleCount, bluetoothCount, airquickCount;
static NSString *state = @"idle", *reason = @"idle", *session = @"none";
static BOOL active, started;

static BOOL AQWriteAll(int fd, const void *buffer, size_t length) {
    const char *p = buffer;
    while (length) {
        ssize_t n = AQ_WRITE(fd, p, length);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return NO;
        p += n; length -= (size_t)n;
    }
    return YES;
}

static BOOL AQSafeFile(int fd) {
    struct stat st;
    return fstat(fd, &st) == 0 && S_ISREG(st.st_mode) && st.st_uid == AQ_OWNER && st.st_nlink == 1;
}

static BOOL AQSafeExisting(const char *name) {
    struct stat st;
    if (fstatat(directory, name, &st, AT_SYMLINK_NOFOLLOW) < 0) return errno == ENOENT;
    return S_ISREG(st.st_mode) && st.st_uid == AQ_OWNER && st.st_nlink == 1;
}

static BOOL AQSetupDirectory(void) {
    struct group *group = getgrnam("mobile");
    if (!group) return NO;
    mobileGID = group->gr_gid;
    const char *path = "/var/mobile/Library/Logs/AirQuickDiagnostics";
    if (mkdir(path, 0750) < 0 && errno != EEXIST) return NO;
    directory = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    struct stat st;
    if (directory < 0 || fstat(directory, &st) < 0 || !S_ISDIR(st.st_mode) || st.st_uid != AQ_OWNER ||
        fchown(directory, AQ_OWNER, mobileGID) < 0 || fchmod(directory, 0750) < 0) {
        if (directory >= 0) close(directory);
        directory = -1;
        return NO;
    }
    return YES;
}

static NSData *AQJSON(NSDictionary *object) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:object options:0 error:nil];
    if (!json) return nil;
    NSMutableData *line = [json mutableCopy];
    [line appendBytes:"\n" length:1];
    return line;
}

static NSString *AQTimestamp(void) {
    static NSISO8601DateFormatter *formatter;
    if (!formatter) formatter = [NSISO8601DateFormatter new];
    return [formatter stringFromDate:[NSDate date]];
}

static BOOL AQStatus(void) {
    if (directory < 0 || !AQSafeExisting("status.json")) return NO;
    NSDictionary *status = @{@"state": state, @"reason": reason, @"eventsSaved": @(eventsSaved),
        @"bytes": @(bytesWritten), @"session": session, @"updatedAt": AQTimestamp(),
        @"diagnostic": @(diagnosticCount), @"ble": @(bleCount),
        @"bluetooth": @(bluetoothCount), @"airquick": @(airquickCount)};
    NSData *data = AQJSON(status);
    if (!data) return NO;
    char temp[80];
    int fd = -1;
    for (int i = 0; i < 8 && fd < 0; ++i) {
        snprintf(temp, sizeof(temp), ".status.%08x.tmp", arc4random());
        fd = openat(directory, temp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
        if (fd < 0 && errno != EEXIST) return NO;
    }
    if (fd < 0) return NO;
    BOOL ok = AQSafeFile(fd) && fchown(fd, AQ_OWNER, mobileGID) == 0 && fchmod(fd, 0640) == 0 &&
        AQWriteAll(fd, data.bytes, data.length) && fsync(fd) == 0;
    if (close(fd) < 0) ok = NO;
    if (ok) ok = AQSafeExisting("status.json") && renameat(directory, temp, directory, "status.json") == 0;
    if (!ok) unlinkat(directory, temp, 0);
    return ok;
}

static void AQRecoverStatus(void) {
    NSDictionary *previous = AQReadDiagnosticStatus();
    if (previous) {
        state = previous[@"state"]; reason = previous[@"reason"]; session = previous[@"session"];
        eventsSaved = [previous[@"eventsSaved"] unsignedIntegerValue];
        bytesWritten = [previous[@"bytes"] unsignedIntegerValue];
        diagnosticCount = [previous[@"diagnostic"] unsignedIntegerValue];
        bleCount = [previous[@"ble"] unsignedIntegerValue];
        bluetoothCount = [previous[@"bluetooth"] unsignedIntegerValue];
        airquickCount = [previous[@"airquick"] unsignedIntegerValue];
        if ([state isEqual:@"running"]) { state = @"error"; reason = @"terminated"; }
    }
    (void)AQStatus();
}

static BOOL AQAppendData(NSData *data, NSUInteger limit) {
    if (!data || data.length > limit || bytesWritten > limit - data.length) return NO;
    if (!AQWriteAll(logFD, data.bytes, data.length)) {
        if (ftruncate(logFD, (off_t)bytesWritten) < 0 || lseek(logFD, (off_t)bytesWritten, SEEK_SET) < 0) bytesWritten = AQMaxBytes;
        return NO;
    }
    bytesWritten += data.length;
    return YES;
}

static BOOL AQAppend(NSDictionary *record, NSUInteger limit) {
    return AQAppendData(AQJSON(record), limit);
}

static void AQFinish(NSString *why, BOOL failed) {
    if (!active) return;
    active = NO;
    ++generation;
    if (stream) { streamCancel(stream); stream = NULL; }
    if (!failed && !eventsSaved) { failed = YES; why = @"no_events"; }
    if (!started && !failed) { failed = YES; why = @"stream_not_started"; }
    BOOL endOK = AQAppend(@{@"source": @"status", @"event": @"end", @"reason": why, @"timestamp": AQTimestamp(),
        @"session": session, @"eventsSaved": @(eventsSaved), @"diagnostic": @(diagnosticCount), @"ble": @(bleCount),
        @"bluetooth": @(bluetoothCount), @"airquick": @(airquickCount)}, AQMaxBytes);
    BOOL syncOK = logFD >= 0 && fsync(logFD) == 0;
    if (logFD >= 0 && close(logFD) < 0) syncOK = NO;
    logFD = -1;
    if (!endOK || !syncOK) { failed = YES; why = @"io_error"; }
    state = failed ? @"error" : @"stopped";
    reason = why;
    (void)AQStatus();
}

static BOOL AQOpenLog(void) {
    int fd = openat(directory, "current.jsonl", O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600);
    if (fd < 0 && errno == EEXIST) fd = openat(directory, "current.jsonl", O_WRONLY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return NO;
    if (!AQSafeFile(fd) || fchown(fd, AQ_OWNER, mobileGID) < 0 || fchmod(fd, 0640) < 0 || ftruncate(fd, 0) < 0) {
        close(fd); return NO;
    }
    logFD = fd;
    return YES;
}

static const char *AQUnqualified(const char *type) {
    while (type && *type && strchr("rnNoORV", *type)) ++type;
    return type;
}

static BOOL AQMethodSignature(Method method, unsigned count, char result, char argument) {
    if (!method || method_getNumberOfArguments(method) != count) return NO;
    char *ret = method_copyReturnType(method);
    char *arg = argument ? method_copyArgumentType(method, 2) : NULL;
    const char *r = AQUnqualified(ret), *a = AQUnqualified(arg);
    BOOL valid = r && *r == result && (!argument || (a && *a == argument));
    free(ret); free(arg);
    return valid;
}

static BOOL AQLoadSPI(void) {
#ifdef AQ_LOGGER_TEST
    if (AQTestForceNoSPI) return NO;
#endif
    if (streamCreate && streamResume && streamCancel && streamSetEvent && eventClass) return YES;
    void *handle = dlopen("/System/Library/PrivateFrameworks/LoggingSupport.framework/LoggingSupport", RTLD_NOW | RTLD_LOCAL);
    if (!handle) return NO;
    streamCreate = (AQStreamCreate)dlsym(handle, "os_activity_stream_for_pid");
    streamResume = (AQStreamAction)dlsym(handle, "os_activity_stream_resume");
    streamCancel = (AQStreamAction)dlsym(handle, "os_activity_stream_cancel");
    streamSetEvent = (AQStreamSetEvent)dlsym(handle, "os_activity_stream_set_event_handler");
    eventClass = NSClassFromString(@"OSActivityEvent");
    BOOL valid = streamCreate && streamResume && streamCancel && streamSetEvent && eventClass &&
        AQMethodSignature(class_getClassMethod(eventClass, @selector(activityEventFromStreamEntry:)), 3, '@', '^') &&
        AQMethodSignature(class_getInstanceMethod(eventClass, @selector(process)), 2, '@', 0) &&
        AQMethodSignature(class_getInstanceMethod(eventClass, @selector(processID)), 2, 'i', 0) &&
        AQMethodSignature(class_getInstanceMethod(eventClass, @selector(eventMessage)), 2, '@', 0);
    if (!valid) {
        streamCreate = NULL; streamResume = NULL; streamCancel = NULL; streamSetEvent = NULL; eventClass = Nil;
        dlclose(handle);
    }
    return valid;
}

static void AQStart(void) {
    if (active) return;
    bytesWritten = eventsSaved = diagnosticCount = bleCount = bluetoothCount = airquickCount = 0;
    session = [NSString stringWithFormat:@"%08x%08x%08x%08x", arc4random(), arc4random(), arc4random(), arc4random()];
    started = NO;
    atomic_store(&overflowReported, false);
    if (directory < 0 && !AQSetupDirectory()) { state = @"error"; reason = @"directory_error"; return; }
    if (!AQSafeExisting("status.json")) { state = @"error"; reason = @"status_error"; return; }
    if (!AQOpenLog()) { state = @"error"; reason = @"log_open_error"; (void)AQStatus(); return; }
    active = YES;
    NSUInteger thisGeneration = ++generation;
    state = @"running"; reason = @"starting";
    if (!AQAppend(@{@"source": @"status", @"event": @"start", @"session": session, @"timestamp": AQTimestamp()}, AQMaxBytes - AQEndReserve) || !AQStatus()) {
        AQFinish(@"io_error", YES); return;
    }
    if (!AQLoadSPI()) { AQFinish(@"stream_unavailable", YES); return; }
    stream = streamCreate(-1, 0x20 | 0x100 | 0x80, ^bool(AQEntry entry, int error) {
        @autoreleasepool {
            if (error || !entry) {
                if (error) dispatch_async(queue, ^{ if (active && generation == thisGeneration) AQFinish(@"stream_error", YES); });
                return true;
            }
            @try {
                id<AQActivityEvent> event = [eventClass activityEventFromStreamEntry:entry];
                if (![event isKindOfClass:eventClass]) return true;
                NSString *process = [event process];
                if (![process isKindOfClass:NSString.class]) return true;
                process = process.lastPathComponent;
                if (![@[@"AirDrop", @"sharingd", @"bluetoothd"] containsObject:process]) return true;
                NSString *message = [event eventMessage];
                int pid = [event processID];
                if (![message isKindOfClass:NSString.class]) return true;
                NSDictionary *record = AQDiagnosticRecord(process, pid, message);
                if (!record) return true;
                if (dispatch_semaphore_wait(pendingRecords, DISPATCH_TIME_NOW) != 0) {
                    if (!atomic_exchange(&overflowReported, true)) dispatch_async(queue, ^{
                        if (active && generation == thisGeneration) AQFinish(@"queue_overflow", YES);
                    });
                    return true;
                }
                dispatch_async(queue, ^{
                    @try {
                    if (!active || generation != thisGeneration) return;
                    NSMutableDictionary *saved = [record mutableCopy];
                    saved[@"timestamp"] = AQTimestamp();
                    NSData *data = AQJSON(saved);
                    if (!data) { AQFinish(@"encode_error", YES); return; }
                    if (data.length > AQMaxBytes - AQEndReserve || bytesWritten > AQMaxBytes - AQEndReserve - data.length) {
                        AQFinish(@"size_limit", NO); return;
                    }
                    if (!AQAppendData(data, AQMaxBytes - AQEndReserve)) { AQFinish(@"io_error", YES); return; }
                    ++eventsSaved;
                    NSString *source = saved[@"source"];
                    if ([source isEqual:@"diagnostic"]) ++diagnosticCount;
                    else if ([source isEqual:@"ble"]) ++bleCount;
                    else if ([source isEqual:@"bluetooth"]) ++bluetoothCount;
                    else if ([source isEqual:@"airquick"]) ++airquickCount;
                    } @finally { dispatch_semaphore_signal(pendingRecords); }
                });
            } @catch (__unused NSException *exception) {
                dispatch_async(queue, ^{ if (active && generation == thisGeneration) AQFinish(@"event_error", YES); });
            }
        }
        return true;
    });
    if (!stream) { AQFinish(@"stream_create_error", YES); return; }
    streamSetEvent(stream, ^(AQStream eventStream, uint32_t event) {
        (void)eventStream;
        dispatch_async(queue, ^{
            if (!active || generation != thisGeneration) return;
            if (event == 1) { started = YES; reason = @"streaming"; if (!AQStatus()) AQFinish(@"status_error", YES); }
            else if (event == 2 || event == 3) AQFinish(@"stream_stopped", YES);
        });
    });
    streamResume(stream);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_SEC), queue, ^{
        if (active && generation == thisGeneration) AQFinish(@"time_limit", NO);
    });
    notify_post("com.yyyywaiwai.airquick.diagnostics.snapshot");
}

#ifndef AQ_LOGGER_TEST
int main(void) {
    @autoreleasepool {
        queue = dispatch_queue_create("com.yyyywaiwai.airquick.diagnostics.logger", DISPATCH_QUEUE_SERIAL);
        pendingRecords = dispatch_semaphore_create(256);
        dispatch_sync(queue, ^{ if (AQSetupDirectory()) AQRecoverStatus(); });
        int startToken, stopToken;
        notify_register_dispatch("com.yyyywaiwai.airquick.diagnostics.start", &startToken, queue, ^(int token) { (void)token; AQStart(); });
        notify_register_dispatch("com.yyyywaiwai.airquick.diagnostics.stop", &stopToken, queue, ^(int token) { (void)token; AQFinish(@"requested", NO); });
        dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), 2 * NSEC_PER_SEC, NSEC_PER_SEC / 10);
        dispatch_source_set_event_handler(timer, ^{ if (active && !AQStatus()) AQFinish(@"status_error", YES); });
        dispatch_resume(timer);
        signal(SIGTERM, SIG_IGN);
        dispatch_source_t sig = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, queue);
        dispatch_source_set_event_handler(sig, ^{ AQFinish(@"terminated", YES); exit(0); });
        dispatch_resume(sig);
        dispatch_main();
    }
}

#endif
