#import <Preferences/PSListController.h>

/// Translation of `key` (the English string) from the bundle's Root.strings table, or `key` itself when there is none.
FOUNDATION_EXPORT NSString *AQLocalizedString(NSString *key);

@interface AQRootListController : PSListController
@end
