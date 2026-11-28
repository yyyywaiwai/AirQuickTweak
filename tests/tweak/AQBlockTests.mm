#import <Foundation/Foundation.h>
#import "../../Sources/AirQuickTweak/AQBlock.h"

int main() {
    @autoreleasepool {
        __block id received = nil;
        NSArray *items = @[@"device"];
        void (^one)(NSArray *) = ^(NSArray *value) { received = value; };
        NSCAssert(AQInvokeHandler(one, items) && received == items, @"object argument");
        __block BOOL called = NO;
        void (^zero)(void) = ^{ called = YES; };
        NSCAssert(AQInvokeHandler(zero, nil) && called, @"no arguments");
        void (^two)(id, id) = ^(id a, id b) { abort(); };
        NSCAssert(!AQInvokeHandler(two, items), @"unexpected signature");
        void (^integer)(int) = ^(int value) { abort(); };
        NSCAssert(!AQInvokeHandler(integer, items), @"non-object argument");
        NSLog(@"AQBlock tests passed");
    }
    return 0;
}
