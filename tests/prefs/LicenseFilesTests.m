// Host test for Sources/AirQuickPrefs/AQLicenseFiles.m: the helpers behind the "Licenses" page.
// Usage: license-files <empty scratch directory>   (see test-license-files.sh)
#import <Foundation/Foundation.h>
#import "AQLicenseFiles.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#define AQCheck(condition, ...) \
    do { \
        if (!(condition)) { \
            fprintf(stderr, "%s:%d: FAIL (%s) %s\n", __FILE__, __LINE__, #condition, \
                    [NSString stringWithFormat:__VA_ARGS__].UTF8String); \
            exit(1); \
        } \
    } while (0)

static const NSUInteger AQOneMebibyte = 1024 * 1024;

static NSString *AQWrite(NSString *directory, NSString *name, NSData *data) {
    NSString *path = [directory stringByAppendingPathComponent:name];
    AQCheck([data writeToFile:path atomically:NO], @"cannot write %@", path);
    return path;
}

static NSData *AQFilled(NSUInteger length) {
    NSMutableData *data = [NSMutableData dataWithLength:length];
    memset(data.mutableBytes, 'a', length);
    return data;
}

static NSString *AQTextOf(NSString *name) {
    return [NSString stringWithFormat:@"Text of %@\nSecond line\n", name];
}

static void AQTestDirectoryForBundlePath(void) {
    NSString *documents = @"usr/share/doc/com.yyyywaiwai.airquick";
    for (NSString *root in @[@"/var/jb", @"/private/preboot/0123ABCD/jb-AbCdEf12/procursus"]) {
        NSString *bundle = [root stringByAppendingPathComponent:@"Library/PreferenceBundles/AirQuickPrefs.bundle"];
        NSString *expected = [root stringByAppendingPathComponent:documents];
        NSString *actual = AQLicenseDirectoryForBundlePath(bundle);
        AQCheck([actual isEqualToString:expected], @"%@ -> %@, expected %@", bundle, actual, expected);
        actual = AQLicenseDirectoryForBundlePath([bundle stringByAppendingString:@"/"]);
        AQCheck([actual isEqualToString:expected], @"%@/ -> %@, expected %@", bundle, actual, expected);
    }
    AQCheck([AQLicenseDirectoryForBundlePath(@"/var/jb/Library/PreferenceBundles/AirQuickPrefs.bundle")
                isEqualToString:@"/var/jb/usr/share/doc/com.yyyywaiwai.airquick"], @"literal /var/jb mapping");
}

int main(int argc, char **argv) {
    @autoreleasepool {
        AQCheck(argc == 2, @"usage: %s <empty scratch directory>", argv[0]);
        NSFileManager *manager = NSFileManager.defaultManager;
        NSString *root = [manager stringWithFileSystemRepresentation:argv[1] length:strlen(argv[1])];

        AQTestDirectoryForBundlePath();

        // Lay the fixture out like an installed package: <root> plays the jailbreak root.
        NSString *bundle = [root stringByAppendingPathComponent:@"Library/PreferenceBundles/AirQuickPrefs.bundle"];
        NSString *directory = AQLicenseDirectoryForBundlePath(bundle);
        AQCheck([directory isEqualToString:[root stringByAppendingPathComponent:@"usr/share/doc/com.yyyywaiwai.airquick"]],
                @"unexpected license directory %@", directory);
        AQCheck([manager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL],
                @"cannot create %@", directory);

        // The 16 files the package installs (Makefile after-stage), deliberately not in display order.
        NSArray<NSString *> *installed = @[
            @"UTF8Range-LICENSE", @"UKEY2-NOTICE", @"UKEY2-LICENSE", @"NlohmannJson-LICENSE", @"MurmurHash3-source.txt",
            @"GoogleProtobuf-LICENSE", @"GoogleNearby-LICENSE", @"BoringSSL-LICENSE", @"Abseil-LICENSE", @"ASN1-LICENSE",
            @"BigInt-LICENSE", @"SwiftECC-LICENSE", @"SwiftProtobuf-LICENSE", @"LICENSE", @"NearDrop-UNLICENSE", @"THIRD_PARTY_NOTICES.md",
        ];
        AQCheck(installed.count == 16, @"fixture must list the 16 installed files");
        for (NSString *name in installed) {
            AQWrite(directory, name, [AQTextOf(name) dataUsingEncoding:NSUTF8StringEncoding]);
        }

        // Entries that must not be listed: a subdirectory, a symlink to a license, a dot-file and an empty file.
        NSString *subdirectory = [directory stringByAppendingPathComponent:@"Directory-LICENSE"];
        AQCheck([manager createDirectoryAtPath:subdirectory withIntermediateDirectories:NO attributes:nil error:NULL],
                @"cannot create %@", subdirectory);
        AQWrite(subdirectory, @"Nested-LICENSE", [AQTextOf(@"Nested-LICENSE") dataUsingEncoding:NSUTF8StringEncoding]);
        NSString *symlinkPath = [directory stringByAppendingPathComponent:@"Linked-LICENSE"];
        AQCheck(symlink("Abseil-LICENSE", symlinkPath.fileSystemRepresentation) == 0, @"cannot create %@", symlinkPath);
        AQWrite(directory, @".Hidden-LICENSE", [AQTextOf(@".Hidden-LICENSE") dataUsingEncoding:NSUTF8StringEncoding]);
        NSString *emptyPath = AQWrite(directory, @"Empty-LICENSE", [NSData data]);

        // Listed like any other regular file, but too large to be shown.
        NSString *oversizedPath = AQWrite(directory, @"Oversized-LICENSE", AQFilled(AQOneMebibyte + 1));

        // Notices first, then by file name ignoring case: "Abseil" sorts before "ASN1" (byte order would not).
        NSArray<NSString *> *expectedNames = @[
            @"THIRD_PARTY_NOTICES.md", @"Abseil-LICENSE", @"ASN1-LICENSE", @"BigInt-LICENSE", @"BoringSSL-LICENSE",
            @"GoogleNearby-LICENSE", @"GoogleProtobuf-LICENSE", @"LICENSE", @"MurmurHash3-source.txt", @"NearDrop-UNLICENSE",
            @"NlohmannJson-LICENSE", @"Oversized-LICENSE", @"SwiftECC-LICENSE", @"SwiftProtobuf-LICENSE",
            @"UKEY2-LICENSE", @"UKEY2-NOTICE", @"UTF8Range-LICENSE",
        ];
        // X-LICENSE -> X, X-UNLICENSE -> X, X-NOTICE -> X (NOTICE), X-source.txt -> X (source), otherwise the file name.
        NSArray<NSString *> *expectedTitles = @[
            @"THIRD_PARTY_NOTICES.md", @"Abseil", @"ASN1", @"BigInt", @"BoringSSL",
            @"GoogleNearby", @"GoogleProtobuf", @"AirQuick (AGPL-3.0-only)", @"MurmurHash3 (source)", @"NearDrop",
            @"NlohmannJson", @"Oversized", @"SwiftECC", @"SwiftProtobuf",
            @"UKEY2", @"UKEY2 (NOTICE)", @"UTF8Range",
        ];
        NSArray<AQLicenseFile *> *files = AQLicenseFilesInDirectory(directory);
        NSArray<NSString *> *names = [files valueForKey:@"fileName"];
        AQCheck([names isEqualToArray:expectedNames], @"listed %@", names);
        for (NSString *excluded in @[@"Directory-LICENSE", @"Nested-LICENSE", @"Linked-LICENSE", @".Hidden-LICENSE", @"Empty-LICENSE"]) {
            AQCheck(![names containsObject:excluded], @"%@ must not be listed", excluded);
        }
        AQCheck([[files valueForKey:@"title"] isEqualToArray:expectedTitles], @"titles %@", [files valueForKey:@"title"]);
        for (NSUInteger index = 0; index < files.count; index++) {
            AQLicenseFile *file = files[index];
            NSString *path = [directory stringByAppendingPathComponent:expectedNames[index]];
            AQCheck([file.path isEqualToString:path], @"path %@", file.path);
            AQCheck(file.isNotices == (index == 0), @"isNotices of %@", file.fileName);
        }

        // Directories that cannot be listed give an empty array.
        AQCheck(AQLicenseFilesInDirectory([root stringByAppendingPathComponent:@"missing"]).count == 0, @"missing directory");
        AQCheck(AQLicenseFilesInDirectory([directory stringByAppendingPathComponent:@"Abseil-LICENSE"]).count == 0, @"regular file as directory");
        AQCheck(AQLicenseFilesInDirectory(@"").count == 0, @"empty path");
        if (geteuid() != 0) { // root ignores directory permissions
            NSString *locked = [root stringByAppendingPathComponent:@"locked"];
            AQCheck([manager createDirectoryAtPath:locked withIntermediateDirectories:NO attributes:nil error:NULL], @"cannot create %@", locked);
            AQWrite(locked, @"Locked-LICENSE", [AQTextOf(@"Locked-LICENSE") dataUsingEncoding:NSUTF8StringEncoding]);
            AQCheck(AQLicenseFilesInDirectory(locked).count == 1, @"readable directory before chmod");
            AQCheck(chmod(locked.fileSystemRepresentation, 0) == 0, @"cannot chmod %@", locked);
            AQCheck(AQLicenseFilesInDirectory(locked).count == 0, @"unreadable directory");
            AQCheck(chmod(locked.fileSystemRepresentation, 0700) == 0, @"cannot restore %@", locked);
        }

        // Text: read as is for a normal file.
        NSString *abseilPath = [directory stringByAppendingPathComponent:@"Abseil-LICENSE"];
        NSString *text = AQLicenseTextAtPath(abseilPath);
        AQCheck([text isEqualToString:AQTextOf(@"Abseil-LICENSE")], @"text %@", text);
        text = AQLicenseTextAtPath(AQWrite(subdirectory, @"Unicode-LICENSE", [@"ライセンス 许可证 ©\n" dataUsingEncoding:NSUTF8StringEncoding]));
        AQCheck([text isEqualToString:@"ライセンス 许可证 ©\n"], @"UTF-8 text %@", text);

        // nil for the oversized file, the symlink, a missing path and a directory.
        AQCheck(AQLicenseTextAtPath(oversizedPath) == nil, @"oversized file must not be read");
        AQCheck(AQLicenseTextAtPath(symlinkPath) == nil, @"symlink must not be followed");
        AQCheck(AQLicenseTextAtPath([directory stringByAppendingPathComponent:@"Missing-LICENSE"]) == nil, @"missing path");
        AQCheck(AQLicenseTextAtPath(subdirectory) == nil, @"directory");
        AQCheck(AQLicenseTextAtPath(@"") == nil, @"empty path");

        // Exactly 1 MiB is still shown; an empty regular file reads as empty text.
        text = AQLicenseTextAtPath(AQWrite(subdirectory, @"Exact-LICENSE", AQFilled(AQOneMebibyte)));
        AQCheck(text.length == AQOneMebibyte, @"1 MiB file gave %lu characters", (unsigned long)text.length);
        text = AQLicenseTextAtPath(emptyPath);
        AQCheck(text != nil && text.length == 0, @"empty file gave %@", text);

        // Bytes that are not valid UTF-8 fall back to ISO Latin-1.
        const char latin1[] = "Copyright \xA9 2021 Jos\xE9\n";
        NSData *latin1Data = [NSData dataWithBytes:latin1 length:sizeof(latin1) - 1];
        AQCheck([[NSString alloc] initWithData:latin1Data encoding:NSUTF8StringEncoding] == nil, @"fixture must be invalid UTF-8");
        text = AQLicenseTextAtPath(AQWrite(subdirectory, @"Latin1-LICENSE", latin1Data));
        AQCheck([text isEqualToString:@"Copyright \u00A9 2021 Jos\u00E9\n"], @"Latin-1 text %@", text);

        puts("PASS license files: directory mapping, listing order, titles, exclusions and text reading");
    }
    return 0;
}
