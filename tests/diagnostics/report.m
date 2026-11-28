#import <Foundation/Foundation.h>
#import <assert.h>
#import <sys/stat.h>
#import <unistd.h>
#import "../../diagnostics/Report.h"

static void Write(NSString *path, NSString *content) {
    assert([content writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
    assert(chmod(path.fileSystemRepresentation, 0600) == 0);
}
static NSString *Status(NSString *state, NSString *session) {
    return [NSString stringWithFormat:@"{\"state\":\"%@\",\"session\":\"%@\",\"reason\":\"requested\",\"updatedAt\":\"2026-11-01T01:00:00Z\",\"eventsSaved\":1,\"bytes\":20,\"diagnostic\":1,\"ble\":0,\"bluetooth\":0,\"airquick\":0,\"secret\":\"SECRET_PIN\"}", state, session];
}
int main(void) { @autoreleasepool {
    char dir[] = "/tmp/airquick-report-test-XXXXXX";
    assert(mkdtemp(dir));
    NSString *root = [NSString stringWithUTF8String:dir];
    NSString *logs = [root stringByAppendingPathComponent:@"logs"];
    assert(mkdir(logs.fileSystemRepresentation, 0700) == 0);
    AQReportTestConfigure(logs, root, geteuid());
    NSString *statusPath = [logs stringByAppendingPathComponent:@"status.json"];
    NSString *logPath = [logs stringByAppendingPathComponent:@"current.jsonl"];
    NSString *session = @"0123456789abcdef0123456789abcdef";
    Write(statusPath, Status(@"stopped", session));
    Write(logPath, [NSString stringWithFormat:@"{\"source\":\"status\",\"event\":\"start\",\"session\":\"%@\"}\n{\"event\":\"heartbeat\"}\n{\"partial\":", session]);
    assert([AQReadDiagnosticStatus()[@"session"] isEqual:session]);
    NSError *error = nil;
    NSURL *url = AQExportDiagnosticReport(&error);
    assert(url && !error);
    NSString *text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    assert([text containsString:@"heartbeat"] && ![text containsString:@"partial"] && ![text containsString:@"SECRET_PIN"] && [text containsString:@"\"export\""]);
    struct stat st; assert(lstat(url.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode) && (st.st_mode & 0777) == 0600 && st.st_nlink == 1);
    Write(statusPath, Status(@"running", session));
    assert(!AQExportDiagnosticReport(&error) && error);
    Write(statusPath, Status(@"stopped", @"ffffffffffffffffffffffffffffffff"));
    url = AQExportDiagnosticReport(&error); assert(url && !error);
    text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    assert(![text containsString:@"heartbeat"] && [text containsString:@"session_mismatch_or_invalid_header"]);
    assert(unlink(logPath.fileSystemRepresentation) == 0);
    assert(symlink("/etc/passwd", logPath.fileSystemRepresentation) == 0);
    url = AQExportDiagnosticReport(&error); assert(url && !error);
    text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    assert([text containsString:@"log_unavailable"] && ![text containsString:@"root:"]);
    assert(unlink(logPath.fileSystemRepresentation) == 0);
    Write(logPath, @"irrelevant");
    NSString *hardlink = [logs stringByAppendingPathComponent:@"hardlink"];
    assert(link(logPath.fileSystemRepresentation, hardlink.fileSystemRepresentation) == 0);
    url = AQExportDiagnosticReport(&error); assert(url && !error);
    text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
    assert([text containsString:@"log_unavailable"]);
    Write(statusPath, @"{not json"); assert(!AQReadDiagnosticStatus() && !AQExportDiagnosticReport(&error));
    Write(statusPath, [Status(@"stopped", session) stringByReplacingOccurrencesOfString:@"\"eventsSaved\":1" withString:@"\"eventsSaved\":true"]);
    assert(!AQReadDiagnosticStatus());
    assert(unlink(statusPath.fileSystemRepresentation) == 0);
    assert(symlink("/etc/passwd", statusPath.fileSystemRepresentation) == 0);
    assert(!AQReadDiagnosticStatus());
    AQReportTestConfigure(root, root, geteuid() + 1); assert(!AQReadDiagnosticStatus());
    [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
    puts("Report tests passed");
} return 0; }
