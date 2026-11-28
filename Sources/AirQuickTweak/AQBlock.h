#import <Foundation/Foundation.h>

// Objective-C block signatures are not part of the method encoding; never guess them.
static BOOL AQInvokeHandler(id handler, id argument) {
    if (!handler) return NO;
    struct BlockLayout { void *isa; int flags; int reserved; void *invoke; void *descriptor; };
    struct BlockLayout *block = (__bridge struct BlockLayout *)handler;
    if (!(block->flags & (1 << 30))) return NO;
    uintptr_t cursor = (uintptr_t)block->descriptor + 2 * sizeof(uintptr_t);
    if (block->flags & (1 << 25)) cursor += 2 * sizeof(uintptr_t);
    const char *signature = *(const char **)cursor;
    if (!signature) return NO;
    NSMethodSignature *method = [NSMethodSignature signatureWithObjCTypes:signature];
    if (!method || method.methodReturnType[0] != 'v') return NO;
    if (method.numberOfArguments == 1) {
        ((void (^)(void))handler)();
        return YES;
    }
    if (method.numberOfArguments == 2 && [method getArgumentTypeAtIndex:1][0] == '@') {
        ((void (^)(id))handler)(argument);
        return YES;
    }
    return NO;
}

