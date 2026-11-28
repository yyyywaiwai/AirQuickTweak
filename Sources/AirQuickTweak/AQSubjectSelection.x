#import "AQSubjectSelection.h"
FOUNDATION_EXPORT void *AQCopyUUIDSubjectValue(const void *, const void *);
static BOOL (^AQSubjectHandler)(NSUUID *);

%group AQSubjectSelection
%hookf(__attribute__((swiftcall)) void, AQSendSubject, const void *value, void * __attribute__((swift_context)) subject) {
    NSUUID *uuid = CFBridgingRelease(AQCopyUUIDSubjectValue(subject, value));
    if (uuid && AQSubjectHandler && AQSubjectHandler(uuid)) { NSLog(@"AirQuick: selection route=subject consumed=1 main=%d", NSThread.isMainThread); return; }
    if (&%orig) {
        %orig(value, subject);
    }
}

BOOL AQInstallSubjectSelection(BOOL (^handler)(NSUUID *)) {
    if (!handler || &%orig) return NO;
    MSImageRef image = MSGetImageByName("/System/Library/Frameworks/Combine.framework/Combine");
    void *entry = image ? MSFindSymbol(image, "_$s7Combine18PassthroughSubjectC4sendyyxF") : NULL;
    if (!entry) return NO;
    AQSubjectHandler = [handler copy];
    %init(AQSubjectSelection, AQSendSubject = entry);
    if (!&%orig) { AQSubjectHandler = nil; return NO; }
    return YES;
}
%end
