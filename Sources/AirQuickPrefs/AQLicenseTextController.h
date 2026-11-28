#import <Preferences/PSViewController.h>

// Specifier properties set by AQLicensesListController on each link.
FOUNDATION_EXPORT NSString *const AQLicensePathKey;  // @"AQLicensePath": absolute path of the license file
FOUNDATION_EXPORT NSString *const AQLicenseTitleKey; // @"AQLicenseTitle": navigation title

/// Shows one license file, read from disk when the page opens. The text is never translated or reformatted.
@interface AQLicenseTextController : PSViewController
@end
