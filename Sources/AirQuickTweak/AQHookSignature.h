#import <Foundation/Foundation.h>
#import <objc/runtime.h>

// Check the return type and every argument before calling a private Objective-C entry point.
static BOOL AQMethodMatchesSignature(Class cls, SEL selector, const char *result, const char *const *arguments, NSUInteger count) {
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    NSMethodSignature *signature = types ? [NSMethodSignature signatureWithObjCTypes:types] : nil;
    if (!signature || signature.numberOfArguments != count + 2) return NO;
    const char *actualResult = signature.methodReturnType;
    if (result[0] == '@' && result[1] != '?') {
        if (actualResult[0] != '@' || actualResult[1] == '?') return NO;
    } else if (strcmp(actualResult, result)) return NO;
    for (NSUInteger i = 0; i < count; i++) {
        const char *actual = [signature getArgumentTypeAtIndex:i + 2], *expected = arguments[i];
        if (expected[0] == '@' && expected[1] != '?') { if (actual[0] != '@' || actual[1] == '?') return NO; }
        else if (strcmp(actual, expected)) return NO;
    }
    return YES;
}

static BOOL AQMethodMatches(Class cls, SEL selector, const char *const *arguments, NSUInteger count) {
    return AQMethodMatchesSignature(cls, selector, @encode(void), arguments, count);
}
