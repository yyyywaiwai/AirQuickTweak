#import "AQLicenseFiles.h"
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *const AQLicenseDocumentationPath = @"usr/share/doc/com.yyyywaiwai.airquick";
static NSString *const AQLicenseNoticesFileName = @"THIRD_PARTY_NOTICES.md";
static const off_t AQLicenseMaximumTextSize = 1024 * 1024;

@interface AQLicenseFile ()
- (instancetype)initWithPath:(NSString *)path fileName:(NSString *)fileName;
@end

@implementation AQLicenseFile

- (instancetype)initWithPath:(NSString *)path fileName:(NSString *)fileName {
    self = [super init];
    if (self) {
        _path = [path copy];
        _fileName = [fileName copy];
        _isNotices = [fileName isEqualToString:AQLicenseNoticesFileName];
        _title = [AQLicenseFile titleForFileName:fileName];
    }
    return self;
}

+ (NSString *)titleForFileName:(NSString *)fileName {
    if ([fileName isEqualToString:@"LICENSE"]) return @"AirQuick (AGPL-3.0-only)";
    static NSString *const rules[][2] = {
        {@"-UNLICENSE", @""},
        {@"-LICENSE", @""},
        {@"-NOTICE", @" (NOTICE)"},
        {@"-source.txt", @" (source)"},
    };
    for (size_t index = 0; index < sizeof(rules) / sizeof(rules[0]); index++) {
        NSString *suffix = rules[index][0];
        if (fileName.length > suffix.length && [fileName hasSuffix:suffix]) {
            NSString *name = [fileName substringToIndex:fileName.length - suffix.length];
            return [name stringByAppendingString:rules[index][1]];
        }
    }
    return [fileName copy];
}

@end

NSString *AQLicenseDirectoryForBundlePath(NSString *bundlePath) {
    // <jbroot>/Library/PreferenceBundles/AirQuickPrefs.bundle -> <jbroot>
    NSString *root = bundlePath ?: @"";
    for (int component = 0; component < 3; component++) {
        root = root.stringByDeletingLastPathComponent;
    }
    return [root stringByAppendingPathComponent:AQLicenseDocumentationPath];
}

NSArray<AQLicenseFile *> *AQLicenseFilesInDirectory(NSString *directory) {
    if (directory.length == 0) return @[];
    NSArray<NSString *> *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL];
    NSMutableArray<AQLicenseFile *> *files = [NSMutableArray array];
    for (NSString *name in names) {
        if ([name hasPrefix:@"."]) continue;
        NSString *path = [directory stringByAppendingPathComponent:name];
        struct stat status;
        // lstat: a symlink is skipped even when it points at a regular file.
        if (lstat(path.fileSystemRepresentation, &status) != 0) continue;
        if (!S_ISREG(status.st_mode) || status.st_size <= 0) continue;
        [files addObject:[[AQLicenseFile alloc] initWithPath:path fileName:name]];
    }
    [files sortUsingComparator:^NSComparisonResult(AQLicenseFile *left, AQLicenseFile *right) {
        if (left.isNotices != right.isNotices) {
            return left.isNotices ? NSOrderedAscending : NSOrderedDescending;
        }
        NSComparisonResult order = [left.fileName caseInsensitiveCompare:right.fileName];
        return order != NSOrderedSame ? order : [left.fileName compare:right.fileName];
    }];
    return [files copy];
}

NSString *AQLicenseTextAtPath(NSString *path) {
    if (path.length == 0) return nil;
    // O_NOFOLLOW rejects a symlink and fstat checks the file that was actually opened;
    // O_NONBLOCK keeps a FIFO from blocking before it is rejected as a non-regular file.
    int descriptor = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (descriptor < 0) return nil;
    NSData *data = nil;
    struct stat status;
    if (fstat(descriptor, &status) == 0 && S_ISREG(status.st_mode) && status.st_size <= AQLicenseMaximumTextSize) {
        // Read one byte past the limit so a file that grew after fstat is still rejected.
        NSMutableData *buffer = [NSMutableData dataWithLength:(NSUInteger)AQLicenseMaximumTextSize + 1];
        NSUInteger length = 0;
        BOOL failed = NO;
        while (length < buffer.length) {
            ssize_t count = read(descriptor, (char *)buffer.mutableBytes + length, buffer.length - length);
            if (count < 0) {
                if (errno == EINTR) continue;
                failed = YES;
                break;
            }
            if (count == 0) break;
            length += (NSUInteger)count;
        }
        if (!failed && length <= (NSUInteger)AQLicenseMaximumTextSize) {
            buffer.length = length;
            data = buffer;
        }
    }
    close(descriptor);
    if (!data) return nil;
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]
        ?: [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
}
