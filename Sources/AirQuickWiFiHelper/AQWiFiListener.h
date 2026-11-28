#import <Foundation/Foundation.h>
#include <errno.h>
#include <sys/stat.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static BOOL AQWiFiSocketPresent(NSString *path) {
    struct stat st;
    return !lstat(path.fileSystemRepresentation, &st) && S_ISSOCK(st.st_mode) && st.st_uid == getuid();
}
static int AQListen(NSString *path) {
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    if (![path getFileSystemRepresentation:address.sun_path maxLength:sizeof(address.sun_path)]) return -1;
    struct stat old;
    if (!lstat(address.sun_path, &old)) {
        if (!AQWiFiSocketPresent(path) || unlink(address.sun_path)) return -1;
    } else if (errno != ENOENT) return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0); if (fd < 0) return -1;
    address.sun_len = sizeof(address);
    if (bind(fd, (struct sockaddr *)&address, sizeof(address)) || chown(address.sun_path, getuid(), getuid() == 0 ? 501 : getgid()) ||
        chmod(address.sun_path, 0660) || listen(fd, 2)) { close(fd); return -1; }
    return fd;
}
static int AQRepairListener(NSString *path, int fd) {
    if (fd >= 0 && AQWiFiSocketPresent(path)) return fd;
    if (fd >= 0) close(fd);
    // iOS can purge an extension's tmp directory while the daemon keeps its old socket open.
    return AQListen(path);
}
