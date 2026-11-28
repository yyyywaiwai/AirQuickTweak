#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Foundation only: these helpers are shared with the host test in tests/prefs.

/// One license file installed by the package under <jbroot>/usr/share/doc/com.yyyywaiwai.airquick.
@interface AQLicenseFile : NSObject
@property (nonatomic, copy, readonly) NSString *path;
@property (nonatomic, copy, readonly) NSString *fileName;
/// Display title derived from the file name (for example "Abseil-LICENSE" becomes "Abseil").
@property (nonatomic, copy, readonly) NSString *title;
/// YES only for THIRD_PARTY_NOTICES.md.
@property (nonatomic, readonly) BOOL isNotices;
- (instancetype)init NS_UNAVAILABLE;
+ (instancetype)new NS_UNAVAILABLE;
@end

/// Maps <jbroot>/Library/PreferenceBundles/AirQuickPrefs.bundle to <jbroot>/usr/share/doc/com.yyyywaiwai.airquick.
FOUNDATION_EXPORT NSString *AQLicenseDirectoryForBundlePath(NSString *bundlePath);

/// Regular, non-hidden, non-empty files directly inside `directory`: THIRD_PARTY_NOTICES.md first, then the rest
/// sorted by file name, case-insensitively. A missing or unreadable directory yields an empty array.
FOUNDATION_EXPORT NSArray<AQLicenseFile *> *AQLicenseFilesInDirectory(NSString *directory);

/// The text of the file, or nil when it is not a regular file, is larger than 1 MiB, or cannot be read.
FOUNDATION_EXPORT NSString *_Nullable AQLicenseTextAtPath(NSString *path);

NS_ASSUME_NONNULL_END
