#import <Foundation/Foundation.h>
#import <unistd.h>
#import <errno.h>
#import <assert.h>

static int simulateShortWrite;
static ssize_t AQTestWrite(int fd, const void *buffer, size_t length) {
    if (simulateShortWrite == 1) {
        simulateShortWrite = 2;
        return write(fd, buffer, length > 3 ? 3 : length);
    }
    if (simulateShortWrite == 2) { errno = ENOSPC; return -1; }
    return write(fd, buffer, length);
}

#define AQ_LOGGER_TEST 1
#import "../../diagnostics/Logger.m"

@interface AQLoggerFixtureEvent : NSObject <AQActivityEvent>
@property(nonatomic, copy) NSString *process, *eventMessage;
@property(nonatomic) int processID;
@end
@implementation AQLoggerFixtureEvent
+ (instancetype)activityEventFromStreamEntry:(AQEntry)entry { return (__bridge id)entry; }
@end

static AQStreamBlock fixtureHandler;
static AQStreamEventBlock fixtureEventHandler;
static AQStream AQFixtureStreamCreate(pid_t pid, uint32_t flags, AQStreamBlock handler) {
    assert(pid == -1 && flags == (0x20 | 0x100 | 0x80));
    fixtureHandler = [handler copy];
    return (AQStream)&fixtureHandler;
}
static void AQFixtureStreamSetEvent(AQStream value, AQStreamEventBlock handler) {
    assert(value == (AQStream)&fixtureHandler);
    fixtureEventHandler = [handler copy];
}
static void AQFixtureStreamResume(AQStream value) { fixtureEventHandler(value, 1); }
static void AQFixtureStreamCancel(AQStream value) { assert(value == (AQStream)&fixtureHandler); }

static NSDictionary *readJSON(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

int main(void) {
    @autoreleasepool {
        char temp[] = "/tmp/airquick-logger-XXXXXX";
        assert(mkdtemp(temp));
        NSString *path = [NSString stringWithUTF8String:temp];
        AQTestUID = geteuid(); mobileGID = getegid();
        AQReportTestConfigure(path, path, geteuid());
        directory = open(temp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
        assert(directory >= 0);

        assert(AQSafeExisting("missing"));
        assert(AQOpenLog());
        assert(AQSafeFile(logFD) && AQSafeExisting("current.jsonl"));
        NSData *five = [@"12345" dataUsingEncoding:NSUTF8StringEncoding];
        assert(AQAppendData(five, 5) && bytesWritten == 5);
        assert(!AQAppendData([@"x" dataUsingEncoding:NSUTF8StringEncoding], 5));
        struct stat st; assert(fstat(logFD, &st) == 0 && st.st_size == 5);
        close(logFD); logFD = -1;

        assert(AQOpenLog()); bytesWritten = 0;
        assert(AQAppendData([@"prefix" dataUsingEncoding:NSUTF8StringEncoding], 100));
        simulateShortWrite = 1;
        assert(!AQAppendData([@"broken" dataUsingEncoding:NSUTF8StringEncoding], 100));
        simulateShortWrite = 0;
        assert(bytesWritten == 6 && fstat(logFD, &st) == 0 && st.st_size == 6);
        assert(AQAppendData([@"!" dataUsingEncoding:NSUTF8StringEncoding], 100));
        close(logFD); logFD = -1;
        assert([[@"prefix!" description] isEqualToString:[NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@"current.jsonl"] encoding:NSUTF8StringEncoding error:nil]]);

        assert(linkat(directory, "current.jsonl", directory, "hardlink", 0) == 0);
        assert(!AQSafeExisting("hardlink") && !AQSafeExisting("current.jsonl"));
        assert(!AQOpenLog());
        assert(unlinkat(directory, "hardlink", 0) == 0);
        assert(symlinkat("current.jsonl", directory, "symlink") == 0);
        assert(!AQSafeExisting("symlink"));
        assert(mkdirat(directory, "folder", 0700) == 0 && !AQSafeExisting("folder"));
        assert(mkfifoat(directory, "fifo", 0600) == 0 && !AQSafeExisting("fifo"));
        AQTestUID = geteuid() == 0 ? 1 : 0;
        assert(!AQSafeExisting("current.jsonl"));
        int existing = openat(directory, "current.jsonl", O_RDONLY | O_NOFOLLOW);
        assert(existing >= 0 && !AQSafeFile(existing)); close(existing);
        AQTestUID = geteuid();

        session = @"0123456789abcdef0123456789abcdef";
        state = @"running"; reason = @"streaming"; eventsSaved = 7;
        assert(AQStatus());
        NSString *statusPath = [path stringByAppendingPathComponent:@"status.json"];
        NSDictionary *first = readJSON(statusPath);
        assert([first[@"state"] isEqual:@"running"] && [first[@"session"] isEqual:session]);
        assert([first[@"updatedAt"] isKindOfClass:NSString.class] && [first[@"eventsSaved"] integerValue] == 7);
        int oldStatus = openat(directory, "status.json", O_RDONLY | O_NOFOLLOW);
        assert(oldStatus >= 0);
        state = @"stopped"; reason = @"requested";
        assert(AQStatus());
        NSDictionary *second = readJSON(statusPath);
        char oldBytes[2048] = {0}; ssize_t oldSize = read(oldStatus, oldBytes, sizeof(oldBytes)); close(oldStatus);
        assert(oldSize > 0);
        NSDictionary *oldJSON = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:oldBytes length:(NSUInteger)oldSize] options:0 error:nil];
        assert([oldJSON[@"state"] isEqual:@"running"] && [second[@"state"] isEqual:@"stopped"]);
        assert(unlinkat(directory, "status.json", 0) == 0);
        assert(symlinkat("current.jsonl", directory, "status.json") == 0);
        assert(!AQStatus());
        assert([[@"prefix!" description] isEqualToString:[NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@"current.jsonl"] encoding:NSUTF8StringEncoding error:nil]]);
        assert(unlinkat(directory, "status.json", 0) == 0);
        assert(AQOpenLog()); bytesWritten = 0; eventsSaved = diagnosticCount = bleCount = bluetoothCount = airquickCount = 0;
        active = YES; started = YES; stream = NULL;
        assert(AQAppend(@{@"source": @"status", @"event": @"start", @"session": session}, AQMaxBytes - AQEndReserve));
        AQFinish(@"requested", NO);
        assert([state isEqual:@"error"] && [reason isEqual:@"no_events"] && logFD == -1);
        NSArray *lines = [[NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@"current.jsonl"] encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"];
        NSDictionary *end = [NSJSONSerialization JSONObjectWithData:[lines[1] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        assert([end[@"session"] isEqual:session] && [end[@"reason"] isEqual:@"no_events"] && [end[@"eventsSaved"] integerValue] == 0);
        assert([readJSON(statusPath)[@"state"] isEqual:@"error"]);
        AQTestForceNoSPI = YES;
        AQStart();
        NSDictionary *failedStatus = readJSON(statusPath);
        assert([failedStatus[@"state"] isEqual:@"error"] && [failedStatus[@"reason"] isEqual:@"stream_unavailable"]);
        assert([failedStatus[@"session"] length] == 32 && ![failedStatus[@"session"] isEqual:@"0123456789abcdef0123456789abcdef"]);
        lines = [[NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@"current.jsonl"] encoding:NSUTF8StringEncoding error:nil] componentsSeparatedByString:@"\n"];
        NSDictionary *start = [NSJSONSerialization JSONObjectWithData:[lines[0] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        end = [NSJSONSerialization JSONObjectWithData:[lines[1] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        assert([start[@"session"] isEqual:failedStatus[@"session"]] && [end[@"session"] isEqual:start[@"session"]]);
        assert([end[@"reason"] isEqual:@"stream_unavailable"]);
        NSString *previousSession = session;
        for (NSString *oldState in @[@"stopped", @"error", @"running", @"idle"]) {
            state = oldState; reason = [oldState isEqual:@"idle"] ? @"idle" : @"requested";
            session = [oldState isEqual:@"idle"] ? @"none" : previousSession;
            eventsSaved = 8; bytesWritten = 42; diagnosticCount = 1; bleCount = 2; bluetoothCount = 3; airquickCount = 2;
            assert(AQStatus());
            state = @"idle"; reason = @"idle"; session = @"none";
            eventsSaved = bytesWritten = diagnosticCount = bleCount = bluetoothCount = airquickCount = 0;
            AQRecoverStatus();
            NSDictionary *recovered = readJSON(statusPath);
            NSString *expectedState = [oldState isEqual:@"running"] ? @"error" : oldState;
            assert([state isEqual:expectedState] && [recovered[@"state"] isEqual:expectedState]);
            assert([reason isEqual:([oldState isEqual:@"running"] ? @"terminated" : ([oldState isEqual:@"idle"] ? @"idle" : @"requested"))]);
            assert([session isEqual:([oldState isEqual:@"idle"] ? @"none" : previousSession)]);
            assert(eventsSaved == 8 && bytesWritten == 42 && diagnosticCount == 1 && bleCount == 2 && bluetoothCount == 3 && airquickCount == 2);
        }
        AQTestForceNoSPI = NO;
        eventClass = AQLoggerFixtureEvent.class;
        streamCreate = AQFixtureStreamCreate; streamResume = AQFixtureStreamResume;
        streamCancel = AQFixtureStreamCancel; streamSetEvent = AQFixtureStreamSetEvent;
        queue = dispatch_queue_create("airquick.logger.fixture", DISPATCH_QUEUE_SERIAL);
        pendingRecords = dispatch_semaphore_create(256);
        dispatch_sync(queue, ^{ AQStart(); });
        dispatch_sync(queue, ^{});
        assert(active && started);
        AQLoggerFixtureEvent *event = [AQLoggerFixtureEvent new];
        event.process = @"/usr/libexec/sharingd"; event.processID = 123;
        event.eventMessage = @"AirQuick: receive mode enabled=1 name=PRIVATE_NAME";
        assert(fixtureHandler((__bridge AQEntry)event, 0));
        dispatch_sync(queue, ^{});
        assert(eventsSaved == 1 && airquickCount == 1);
        assert(fixtureHandler((__bridge AQEntry)@"not an event", 0));
        event.process = @"unrelated";
        assert(fixtureHandler((__bridge AQEntry)event, 0));
        dispatch_sync(queue, ^{});
        assert(eventsSaved == 1);
        dispatch_sync(queue, ^{ AQFinish(@"requested", NO); });
        assert([state isEqual:@"stopped"] && [reason isEqual:@"requested"]);
        NSString *log = [NSString stringWithContentsOfFile:[path stringByAppendingPathComponent:@"current.jsonl"] encoding:NSUTF8StringEncoding error:nil];
        assert(![log containsString:@"PRIVATE_NAME"]);
        lines = [log componentsSeparatedByString:@"\n"];
        NSDictionary *saved = [NSJSONSerialization JSONObjectWithData:[lines[1] dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        assert([saved[@"pid"] intValue] == 123 && [saved[@"process"] isEqual:@"sharingd"]);
        assert([saved[@"values"][@"enabled"] intValue] == 1);
        close(directory); directory = -1;
        assert([[NSFileManager defaultManager] removeItemAtPath:path error:nil]);
        puts("logger fixture OK");
    }
    return 0;
}
