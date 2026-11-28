#import "../../Sources/AirQuickWiFiHelper/AQWiFiListener.h"
#include <assert.h>
#include <errno.h>

static void ConnectAndAccept(NSString *path, int listener) {
    struct sockaddr_un address = {.sun_family = AF_UNIX, .sun_len = sizeof(address)};
    assert([path getFileSystemRepresentation:address.sun_path maxLength:sizeof(address.sun_path)]);
    int client = socket(AF_UNIX, SOCK_STREAM, 0); assert(client >= 0);
    assert(!connect(client, (struct sockaddr *)&address, sizeof(address)));
    int peer = accept(listener, NULL, NULL); assert(peer >= 0);
    close(peer); close(client);
}
int main(void) { @autoreleasepool {
    char directory[] = "/tmp/aq-listener.XXXXXX"; assert(mkdtemp(directory));
    NSString *base = @(directory), *path = [base stringByAppendingPathComponent:@"aqw"];
    int fd = AQRepairListener(path, -1); assert(fd >= 0 && AQWiFiSocketPresent(path));
    struct stat st; assert(!lstat(path.fileSystemRepresentation, &st) && (st.st_mode & 0777) == 0660);
    assert(AQRepairListener(path, fd) == fd); ConnectAndAccept(path, fd);
    assert(!unlink(path.fileSystemRepresentation));
    assert(!AQWiFiSocketPresent(path));
    fd = AQRepairListener(path, fd); assert(fd >= 0); ConnectAndAccept(path, fd);
    close(fd); assert(!unlink(path.fileSystemRepresentation));
    assert(!rmdir(directory));
    assert(AQRepairListener(path, -1) == -1);
    assert(!mkdir(directory, 0700));
    fd = AQRepairListener(path, -1); assert(fd >= 0); ConnectAndAccept(path, fd);
    close(fd); assert(!unlink(path.fileSystemRepresentation));
    assert([@"do not overwrite" writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
    assert(AQRepairListener(path, -1) == -1);
    assert([[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil] isEqual:@"do not overwrite"]);
    assert(!unlink(path.fileSystemRepresentation));
    assert(!symlink("/tmp", path.fileSystemRepresentation));
    assert(AQRepairListener(path, -1) == -1);
    assert(!lstat(path.fileSystemRepresentation, &st) && S_ISLNK(st.st_mode));
    assert(!unlink(path.fileSystemRepresentation)); assert(!rmdir(directory));
    puts("PASS real Wi-Fi listener survives tmp purge, retries absent directory, preserves regular files and symlinks");
} return 0; }
