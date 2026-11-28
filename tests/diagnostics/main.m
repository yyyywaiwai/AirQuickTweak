#define AQ_DIAGNOSTICS_TEST 1
#import "AQDiagnostics.inc"
#import "../../diagnostics/Filter.h"
#import <CoreFoundation/CoreFoundation.h>
#include <assert.h>

static BOOL called;
@interface AQDiagnosticsFixture : NSObject
- (id)objectValue;
- (int)integerValue;
- (id)objectWithArgument:(id)value;
- (id)nilValue;
+ (id)classValue;
@end
@implementation AQDiagnosticsFixture
- (id)objectValue { called = YES; return @"fixture"; }
- (int)integerValue { called = YES; return 1; }
- (id)objectWithArgument:(id)value { called = YES; return value; }
- (id)nilValue { return nil; }
+ (id)classValue { return @"class fixture"; }
@end

int main(void) {
    @autoreleasepool {
        NSString *status = @"Package: unrelated\nVersion: secret\nStatus: install ok installed\n\nPackage: com.yyyywaiwai.airquick\nVersion: 0.1.0\nArchitecture: iphoneos-arm64\nStatus: install ok installed\n";
        NSDictionary *package = AQPackage(status, @"com.yyyywaiwai.airquick");
        assert([package[@"present"] boolValue] && [package[@"installed"] boolValue]);
        assert([package[@"version"] isEqual:@"0.1.0"]);
        assert(![AQPackage(status, @"dev.airquick")[@"present"] boolValue]);
        assert([AQToken(@"hello\nsecret") isEqual:@"unavailable"]);
        assert([AQToken(@[]) isEqual:@"unavailable"]);
        assert([AQMode(@"Everyone", YES, 3.4)[@"value"] isEqual:@"Everyone"]);
        assert([AQMode(@[@"Everyone"], YES, 0)[@"value"] isEqual:@"other"]);
        assert([AQMode(nil, NO, 0)[@"value"] isEqual:@"missing"]);
        assert([AQMode(@"Everyone", YES, 3.4)[@"elapsedMs"] isEqual:@3]);
        NSDictionary *method = AQMethod(@"AQDiagnosticsFixture", @"objectValue");
        assert([method[@"present"] boolValue] && !called);
        assert([method[@"arguments"] isEqual:@2]);
        assert(![AQMethod(@"MissingDiagnosticsClass", @"init")[@"present"] boolValue]);
        for (NSString *name in @[@"AQDiagnosticsFixture", @"MissingDiagnosticsClass"]) {
            NSMutableDictionary *producer = [AQMethod(name, @"objectValue") mutableCopy];
            producer[@"event"] = @"method";
            NSData *json = [NSJSONSerialization dataWithJSONObject:producer options:0 error:nil];
            NSString *message = [@"AirQuickDiagnostics: " stringByAppendingString:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
            NSDictionary *saved = AQDiagnosticRecord(@"AirDrop", 1, message);
            assert(saved[@"present"] && CFGetTypeID((__bridge CFTypeRef)saved[@"present"]) == CFBooleanGetTypeID());
            assert([saved[@"present"] boolValue] == [producer[@"present"] boolValue]);
            assert(!called);
        }
        for (NSDictionary *producer in AQDiagnosticCapabilities(@"initial")) {
            NSData *json = [NSJSONSerialization dataWithJSONObject:producer options:0 error:nil];
            NSString *message = [@"AirQuickDiagnostics: " stringByAppendingString:[[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
            NSDictionary *saved = AQDiagnosticRecord(@"AirDrop", 1, message);
            assert([saved[@"phase"] isEqual:@"initial"] && saved[@"available"] && saved[@"missing"]);
        }
        AQDiagnosticsFixture *fixture = [AQDiagnosticsFixture new];
        assert(!AQGetter(fixture, @"integerValue") && !called);
        assert(!AQGetter(fixture, @"objectWithArgument:") && !called);
        assert(!AQGetter(nil, @"objectValue") && !called);
        assert(!AQGetter(fixture, @"nilValue") && !called);
        assert([AQGetter(AQDiagnosticsFixture.class, @"classValue") isEqual:@"class fixture"]);
        assert([AQGetter(fixture, @"objectValue") isEqual:@"fixture"] && called);
        assert(!AQGetter(fixture, @"missing"));
        NSDictionary *transfer = AQTransfer(@{@"direction": @"incoming", @"state": @"receiving", @"pin": @"1234", @"name": @"secret"});
        assert(transfer.count == 2 && [transfer[@"state"] isEqual:@"receiving"]);
        for (NSNumber *fraction in @[@0, @0.85, @1]) {
            NSDictionary *progress = AQTransferAtTime(@{@"id": @"private-progress", @"direction": @"incoming",
                @"state": @"receiving", @"progress": fraction, @"pin": @"1234", @"name": @"secret"}, 100);
            assert([progress[@"progressPermille"] isEqual:@((NSUInteger)(fraction.doubleValue * 1000))]);
            NSMutableDictionary *producer = [progress mutableCopy]; producer[@"event"] = @"transfer";
            NSString *message = [@"AirQuickDiagnostics: " stringByAppendingString:[[NSString alloc]
                initWithData:[NSJSONSerialization dataWithJSONObject:producer options:0 error:nil] encoding:NSUTF8StringEncoding]];
            NSDictionary *saved = AQDiagnosticRecord(@"sharingd", 1, message);
            assert([saved[@"progressPermille"] isEqual:progress[@"progressPermille"]]);
            assert(!progress[@"id"] && !progress[@"pin"] && !progress[@"name"] && !progress[@"progress"]);
        }
        for (id fraction in @[@YES, @NO, @"0.85", NSNull.null, @(-0.1), @1.01, @(NAN), @(INFINITY), @(-INFINITY)])
            assert(!AQTransferAtTime(@{@"progress": fraction}, 100)[@"progressPermille"]);
        assert([AQTransfer(@{@"state": @"secret", @"direction": @123})[@"state"] isEqual:@"other"]);
        AQTransferTokens = nil; AQTransferCounter = 0;
        NSDictionary *consent = @{@"id": @"private-transfer-A", @"state": @"consent", @"direction": @"incoming", @"pin": @"1234"};
        NSString *first = AQTransferAtTime(consent, 100)[@"localToken"];
        NSString *second = AQTransferAtTime(@{@"id": @"private-transfer-B", @"state": @"consent"}, 101)[@"localToken"];
        assert(first && second && ![first isEqual:second]);
        NSDictionary *end = AQTransferAtTime(@{@"id": @"private-transfer-A", @"state": @"cancelled"}, 102);
        assert([end[@"localToken"] isEqual:first]);
        assert([AQTransferAtTime(@{@"id": @"private-transfer-A", @"state": @"cancelled"}, 103)[@"localToken"] isEqual:first]);
        assert(![AQTransferAtTime(consent, 104)[@"localToken"] isEqual:first]);
        NSData *safe = [NSJSONSerialization dataWithJSONObject:end options:0 error:nil];
        NSString *text = [[NSString alloc] initWithData:safe encoding:NSUTF8StringEncoding];
        assert(![text containsString:@"private-transfer"] && ![text containsString:@"1234"]);
        assert(![AQTransferAtTime(consent, 705)[@"localToken"] isEqual:first]);
        AQTransferTokens = nil; AQTransferCounter = 0;
        for (NSUInteger i = 0; i < 128; ++i) assert(AQTransferAtTime(@{@"id": [NSString stringWithFormat:@"private-%lu", (unsigned long)i], @"state": @"consent"}, 100)[@"localToken"]);
        assert(!AQTransferAtTime(@{@"id": @"private-overflow", @"state": @"consent"}, 100)[@"localToken"]);
        assert(AQTransferTokens.count == 128);
        (void)AQTransferAtTime(@{@"id": @"private-0", @"state": @"cancelled"}, 101);
        assert(AQTransferAtTime(@{@"id": @"private-overflow", @"state": @"consent"}, 102)[@"localToken"]);
        assert(AQTransferTokens.count == 128);
        AQTransferTokens = nil; AQTransferCounter = 0;
        AQQueue = dispatch_queue_create("test.diagnostic.observer", DISPATCH_QUEUE_SERIAL);
        NSMutableArray *captured = [NSMutableArray array];
        AQTestLogHandler = ^(NSDictionary *producer) {
            NSData *data = [NSJSONSerialization dataWithJSONObject:producer options:0 error:nil];
            NSString *message = [@"AirQuickDiagnostics: " stringByAppendingString:[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding]];
            NSDictionary *saved = AQDiagnosticRecord(@"sharingd", 1, message);
            assert(saved); [captured addObject:saved];
        };
        AQObserveTransfer([NSNotification notificationWithName:@"AQTransferChanged" object:nil userInfo:consent]);
        dispatch_sync(AQQueue, ^{});
        NSUInteger consentCapabilities = 0;
        for (NSDictionary *item in captured) if ([item[@"event"] isEqual:@"capability"] && [item[@"phase"] isEqual:@"consent"]) ++consentCapabilities;
        assert(consentCapabilities == 6);
        AQObserveTransfer([NSNotification notificationWithName:@"AQTransferChanged" object:nil userInfo:@{@"id": consent[@"id"], @"direction": @"incoming", @"state": @"cancelled"}]);
        assert([captured.firstObject[@"localToken"] isEqual:captured.lastObject[@"localToken"]]);
        NSString *capturedJSON = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:captured options:0 error:nil] encoding:NSUTF8StringEncoding];
        assert(![capturedJSON containsString:@"private-transfer"] && ![capturedJSON containsString:@"1234"]);
        AQTestLogHandler = nil;
        assert(AQSnapshotRequestDue(100));
        assert(!AQSnapshotRequestDue(100.5));
        assert(AQSnapshotRequestDue(101));
        char path[] = "/tmp/airquick-diagnostics-test-XXXXXX";
        int fd = mkstemp(path); assert(fd >= 0);
        assert(write(fd, "abc", 3) == 3); close(fd);
        assert([AQSHA256(@(path)) isEqual:@"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"]);
        unlink(path);
        assert([AQSHA256(@(path)) isEqual:@"unavailable"]);
        puts("DIAGNOSTICS NATIVE TESTS PASSED");
    }
}
