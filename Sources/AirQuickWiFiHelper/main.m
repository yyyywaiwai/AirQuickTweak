#import "AQWiFiJoiner.h"
#import "AQWiFiProtocol.h"
#import "AQWiFiListener.h"
#if __has_include(<libproc.h>)
#import <libproc.h>
#else
#define PROC_PIDPATHINFO_MAXSIZE 4096
extern int proc_pidpath(int pid, void *buffer, uint32_t buffersize);
#endif
#include <signal.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <poll.h>

volatile sig_atomic_t AQWiFiStopping;
static void AQStop(int signal) { AQWiFiStopping = 1; }
static BOOL AQAuthenticate(int fd) {
    uid_t uid; gid_t gid; pid_t pid = 0; socklen_t size = sizeof(pid);
    char path[PROC_PIDPATHINFO_MAXSIZE] = {};
    return !getpeereid(fd, &uid, &gid) && !getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) &&
        pid > 0 && proc_pidpath(pid, path, sizeof(path)) > 0 && AQWiFiAllowedClient(uid, @(path));
}
static NSArray<NSString *> *AQSocketPaths(void) {
    NSMutableArray *paths = [NSMutableArray arrayWithObject:@"/var/mobile/Library/Caches/aqw"];
    NSString *base = @"/var/mobile/Containers/Data/PluginKitPlugin";
    for (NSString *entry in [NSFileManager.defaultManager contentsOfDirectoryAtPath:base error:nil]) {
        if (![[NSUUID alloc] initWithUUIDString:entry]) continue;
        NSString *home = [base stringByAppendingPathComponent:entry];
        NSDictionary *metadata = [NSDictionary dictionaryWithContentsOfFile:[home stringByAppendingPathComponent:@".com.apple.mobile_container_manager.metadata.plist"]];
        if ([metadata[@"MCMMetadataIdentifier"] isEqual:@"com.apple.Sharing.AirDrop"])
            [paths addObject:[home stringByAppendingPathComponent:@"tmp/aqw"]];
    }
    return paths;
}
int main(void) { @autoreleasepool {
    if (getuid() != 0) return 1;
    signal(SIGTERM, AQStop); signal(SIGINT, AQStop); signal(SIGPIPE, SIG_IGN); umask(0077);
    NSMutableArray *paths = [AQSocketPaths() mutableCopy];
    NSMutableArray<NSNumber *> *listeners = [NSMutableArray array];
    for (NSString *path in paths) [listeners addObject:@(AQListen(path))];
    NSLog(@"AirQuickWiFi: paths=%lu", (unsigned long)paths.count);
    AQWiFiJoiner *joiner = [AQWiFiJoiner new]; if (!joiner) return 3;
    __block BOOL rescan = NO;
    int directory = open("/var/mobile/Containers/Data/PluginKitPlugin", O_EVTONLY | O_CLOEXEC);
    dispatch_source_t changes = directory >= 0 ? dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE,
        directory, DISPATCH_VNODE_WRITE, dispatch_get_main_queue()) : nil;
    if (changes) { dispatch_source_set_event_handler(changes, ^{ rescan = YES; }); dispatch_resume(changes); }
    CFAbsoluteTime repairAt = 0;
    while (!AQWiFiStopping) { @autoreleasepool {
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, .001, false);
        if (rescan) {
            rescan = NO;
            for (NSString *path in AQSocketPaths()) if (![paths containsObject:path]) {
                [paths addObject:path]; [listeners addObject:@(AQListen(path))];
            }
        }
        if (CFAbsoluteTimeGetCurrent() >= repairAt) {
            repairAt = CFAbsoluteTimeGetCurrent() + 1;
            for (NSUInteger i = 0; i < paths.count; i++)
                listeners[i] = @(AQRepairListener(paths[i], listeners[i].intValue));
        }
        struct pollfd fds[listeners.count];
        for (NSUInteger i = 0; i < listeners.count; i++) fds[i] = (struct pollfd){listeners[i].intValue, POLLIN, 0};
        if (poll(fds, (nfds_t)listeners.count, 250) <= 0) continue;
        for (NSUInteger i = 0; i < listeners.count && !AQWiFiStopping; i++) {
            if (!(fds[i].revents & POLLIN)) continue;
            int fd = accept(fds[i].fd, NULL, NULL); if (fd < 0) continue;
            if (!AQAuthenticate(fd)) { NSLog(@"AirQuickWiFi: client rejected"); close(fd); continue; }
            struct timeval timeout = {5, 0};
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
            NSDictionary *request = AQWiFiReadPacket(fd);
            BOOL joined = AQWiFiValidRequest(request) && [joiner join:request lease:fd];
            NSLog(@"AirQuickWiFi: join result=%d", joined);
            if (AQWiFiWritePacket(fd, @{@"ok": @(joined)}) && joined) {
                // The socket is the lease: process death, cancel and disconnect all release it.
                while (!AQWiFiStopping && AQWiFiLeaseAlive(fd))
                    CFRunLoopRunInMode(kCFRunLoopDefaultMode, .1, false);
            }
            [joiner restore]; close(fd);
        }
    }}
    [joiner restore];
    if (changes) dispatch_source_cancel(changes);
    if (directory >= 0) close(directory);
    for (NSNumber *fd in listeners) close(fd.intValue);
    for (NSString *path in paths) { struct stat st; if (!lstat(path.fileSystemRepresentation, &st) && S_ISSOCK(st.st_mode) && st.st_uid == 0) unlink(path.fileSystemRepresentation); }
} return 0; }
