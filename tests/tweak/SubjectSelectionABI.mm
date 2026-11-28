#import "AQSubjectSelection.inc"
#import <dlfcn.h>
static NSUUID *owned;
typedef void AQSubjectSend(const void *, void * __attribute__((swift_context))) __attribute__((swiftcall));
static AQSubjectSend *hookedSend;
static BOOL missingImage, missingSymbol, missingOriginal;
extern "C" void MSHookFunction(void *entry, void *replacement, void **original) {
    hookedSend = (AQSubjectSend *)replacement;
    *original = missingOriginal ? NULL : entry;
}
extern "C" MSImageRef MSGetImageByName(const char *path) {
    NSCAssert(!strcmp(path, "/System/Library/Frameworks/Combine.framework/Combine"), @"lookup belongs to Combine");
    return missingImage ? NULL : (MSImageRef)dlopen(path, RTLD_LAZY);
}
extern "C" void *MSFindSymbol(MSImageRef image, const char *symbol) {
    NSCAssert(image && !strcmp(symbol, "_$s7Combine18PassthroughSubjectC4sendyyxF"), @"scoped Swift symbol lookup");
    return missingSymbol ? NULL : dlsym((void *)image, symbol + 1);
}
extern "C" void AQTestInstallSubject(void) {
    owned = [[NSUUID alloc] initWithUUIDString:@"40123456-789A-4BCD-8EF0-123456789ABC"];
    NSCAssert(!AQInstallSubjectSelection(nil), @"missing handler leaves hook untouched");
    BOOL (^handler)(NSUUID *) = ^BOOL(NSUUID *uuid) { return [uuid isEqual:owned]; };
    missingImage = YES;
    NSCAssert(!AQInstallSubjectSelection(handler) && !hookedSend, @"missing Combine image is not hooked");
    missingImage = NO; missingSymbol = YES;
    NSCAssert(!AQInstallSubjectSelection(handler) && !hookedSend, @"missing Swift symbol is not hooked");
    missingSymbol = NO; missingOriginal = YES;
    NSCAssert(!AQInstallSubjectSelection(handler) && !AQSubjectHandler, @"missing original removes the selection handler");
    missingOriginal = NO;
    NSCAssert(AQInstallSubjectSelection(handler), @"Combine symbol exists");
    NSCAssert(!AQInstallSubjectSelection(^BOOL(NSUUID *uuid) { return NO; }), @"a second install keeps the original handler");
}
extern "C" void AQTestSendSubject(void *subject, const void *value) { hookedSend(value, subject); }
