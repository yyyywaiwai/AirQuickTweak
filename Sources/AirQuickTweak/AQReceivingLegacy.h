#import <Foundation/Foundation.h>
#import "AQHookSignature.h"

// Metadata only: capability reporting must not load a framework or create a transfer.
static BOOL AQReceivingLegacyClassesMatch(Class info, Class client) {
    const char *object[] = {"@"}, *boolean[] = {@encode(BOOL)};
    const char *update[] = {"@", @encode(NSInteger), "@", "@?"};
    if (!AQMethodMatchesSignature(info, @selector(init), "@", NULL, 0) ||
        !AQMethodMatchesSignature(info, @selector(dictionaryRepresentation), "@", NULL, 0) ||
        !AQMethodMatches(info, @selector(setAutoAccept:), boolean, 1) ||
        !AQMethodMatches(info, @selector(setHideProgress:), boolean, 1)) return NO;
    for (NSString *name in @[@"setSenderName:", @"setPreviewImageData:", @"setBundleID:",
                            @"setFiles:", @"setSourceBundleIdentifier:", @"setItemsDescription:"])
        if (!AQMethodMatches(info, NSSelectorFromString(name), object, 1)) return NO;
    return AQMethodMatchesSignature(client, @selector(init), "@", NULL, 0) &&
        AQMethodMatches(client, @selector(setDelegate:), object, 1) &&
        AQMethodMatches(client, @selector(activate), NULL, 0) &&
        AQMethodMatches(client, @selector(invalidate), NULL, 0) &&
        AQMethodMatches(client, @selector(updateTransferWithIdentifier:withState:information:completionHandler:), update, 4);
}
