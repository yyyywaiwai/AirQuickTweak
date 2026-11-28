#import <Foundation/Foundation.h>
#import <assert.h>
#import <CoreFoundation/CoreFoundation.h>
#import "../../diagnostics/Filter.h"

static NSString *JSON(NSDictionary *record) {
    return [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:record options:0 error:NULL] encoding:NSUTF8StringEncoding];
}

int main(void) { @autoreleasepool {
    NSString *secret = @"SECRET_PIN_4567";
    NSString *uuid = @"9349f7f0-bddd-4eea-92d3-682544563fac";
    NSDictionary *diag = AQDiagnosticRecord(@"AirDrop", 12, [NSString stringWithFormat:@"AirQuickDiagnostics: {\"event\":\"ui\",\"seq\":3,\"class\":\"AirDropBrowserViewController\",\"navigationClass\":\"UINavigationController\",\"requestSelector\":true,\"encoding\":\"v32@0:8@16@?24\",\"pin\":\"%@\",\"name\":\"%@\"}", secret, uuid]);
    assert([diag[@"class"] isEqual:@"AirDropBrowserViewController"] && [diag[@"requestSelector"] boolValue]);
    assert(![JSON(diag) containsString:secret] && ![JSON(diag) containsString:uuid]);
    assert(!AQDiagnosticRecord(@"other", 1, @"AirQuickDiagnostics: {\"event\":\"heartbeat\"}"));
    assert(!AQDiagnosticRecord(@"AirDrop", 1, @"AirQuickDiagnostics: {\"event\":\"nope\"}"));
    assert(!AQDiagnosticRecord(@"AirDrop", 1, @"AirQuickDiagnostics: {\"event\":"));
    NSDictionary *bad = AQDiagnosticRecord(@"AirDrop", 1, @"AirQuickDiagnostics: {\"event\":\"devices\",\"seq\":true,\"count\":1.5}");
    assert(bad && !bad[@"seq"] && !bad[@"count"]);
    assert([AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"environment\",\"version\":\"0.2.0\"}")[@"version"] isEqual:@"0.2.0"]);
    NSDictionary *booleanFields = @{@"environment": @[@"rootlessLayoutPresent"], @"package": @[@"present", @"installed"], @"image": @[@"loaded", @"statSucceeded"], @"framework": @[@"loaded"], @"class": @[@"present"], @"method": @[@"present"], @"symbol": @[@"present"], @"mode": @[@"synchronized", @"bridgePresent"], @"ui": @[@"requestSelector", @"main"], @"capability": @[@"available"]};
    for (NSString *event in booleanFields) for (NSString *field in booleanFields[event]) {
        for (NSString *value in @[@"true", @"false", @"0", @"1"]) {
            NSString *line = [NSString stringWithFormat:@"AirQuickDiagnostics: {\"event\":\"%@\",\"%@\":%@}", event, field, value];
            NSDictionary *record = AQDiagnosticRecord(@"AirDrop", 1, line);
            assert(record[field] && CFGetTypeID((__bridge CFTypeRef)record[field]) == CFBooleanGetTypeID());
            assert([record[field] boolValue] == ([value isEqual:@"true"] || [value isEqual:@"1"]));
        }
        for (NSString *value in @[@"\"1\"", @"0.0", @"1.0", @"2", @"-1", @"null"]) {
            NSString *line = [NSString stringWithFormat:@"AirQuickDiagnostics: {\"event\":\"%@\",\"%@\":%@}", event, field, value];
            assert(!AQDiagnosticRecord(@"AirDrop", 1, line)[field]);
        }
    }
    NSDictionary *framework = AQDiagnosticRecord(@"AirDrop", 1, @"AirQuickDiagnostics: {\"event\":\"framework\",\"phase\":\"initial\",\"name\":\"ClassroomKit\",\"loaded\":1,\"path\":\"SECRET_PATH\"}");
    assert([framework[@"name"] isEqual:@"ClassroomKit"] && [framework[@"phase"] isEqual:@"initial"] && [framework[@"loaded"] boolValue] && ![JSON(framework) containsString:@"SECRET_PATH"]);
    assert(!AQDiagnosticRecord(@"AirDrop", 1, @"AirQuickDiagnostics: {\"event\":\"framework\",\"name\":\"SECRET_NAME\"}")[@"name"]);
    NSDictionary *capability = AQDiagnosticRecord(@"AirDrop", 1, @"AirQuickDiagnostics: {\"event\":\"capability\",\"phase\":\"consent\",\"stage\":\"receiver_api\",\"available\":1,\"missing\":0}");
    assert([capability[@"phase"] isEqual:@"consent"] && [capability[@"stage"] isEqual:@"receiver_api"] && [capability[@"available"] boolValue] && capability[@"missing"]);
    assert([AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"environment\",\"version\":\"0.2.1\"}")[@"version"] isEqual:@"0.2.1"]);
    assert([AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"environment\",\"version\":\"0.2.2\"}")[@"version"] isEqual:@"0.2.2"]);
    assert([AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"environment\",\"version\":\"0.2.3\"}")[@"version"] isEqual:@"0.2.3"]);
    assert([AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"environment\",\"version\":\"0.2.4\"}")[@"version"] isEqual:@"0.2.4"]);
    for (NSNumber *value in @[@0, @850, @1000]) {
        NSString *line = [NSString stringWithFormat:@"AirQuickDiagnostics: {\"event\":\"transfer\",\"progressPermille\":%@,\"pin\":\"1234\",\"name\":\"secret\"}", value];
        NSDictionary *record = AQDiagnosticRecord(@"sharingd", 1, line);
        assert([record[@"progressPermille"] isEqual:value] && !record[@"pin"] && !record[@"name"]);
    }
    for (NSString *value in @[@"-1", @"1001", @"true", @"false", @"850.0", @"1e3", @"NaN", @"Infinity", @"null", @"\"850\""]) {
        NSString *line = [NSString stringWithFormat:@"AirQuickDiagnostics: {\"event\":\"transfer\",\"progressPermille\":%@}", value];
        assert(!AQDiagnosticRecord(@"sharingd", 1, line)[@"progressPermille"]);
    }
    assert([AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"transfer\",\"localToken\":\"t1\"}")[@"localToken"] isEqual:@"t1"]);
    assert(!AQDiagnosticRecord(@"sharingd", 1, @"AirQuickDiagnostics: {\"event\":\"transfer\",\"localToken\":\"t01\"}")[@"localToken"]);
    NSDictionary *ble = AQDiagnosticRecord(@"AirDrop", 1, [NSString stringWithFormat:@"AQBLE-DIAG:cb_disconnect ok=0 code=42 peer=%@ name=%@", uuid, secret]);
    assert([ble[@"values"][@"code"] intValue] == 42 && ![JSON(ble) containsString:secret] && ![JSON(ble) containsString:uuid]);
    assert(!AQDiagnosticRecord(@"AirDrop", 1, @"AQBLE-DIAG:invalid code=1"));
    for (NSString *event in @[@"scan_start", @"l2cap_open_start", @"cb_connect_request"]) {
        NSString *line = [NSString stringWithFormat:@" \tAQBLE-DIAG:%@\r\n", event];
        NSDictionary *record = AQDiagnosticRecord(@"AirDrop", 1, line);
        assert([record[@"event"] isEqual:event] && [record[@"source"] isEqual:@"ble"]);
    }
    assert(!AQDiagnosticRecord(@"AirDrop", 1, @"AQBLE-DIAG:cb_disconnect code=9223372036854775808")[@"values"][@"code"]);
    NSDictionary *air = AQDiagnosticRecord(@"sharingd", 1, @"AirQuick: receive mode enabled=1 name=SECRET_PIN_4567");
    assert([air[@"values"][@"enabled"] intValue] == 1 && ![JSON(air) containsString:secret]);
    assert(!AQDiagnosticRecord(@"sharingd", 1, @"AirQuick: receive ask pin=1234"));
    NSArray *receiveTests = @[
        @[@"discovery result ok=0 code=1 name=SECRET", @"discovery result", @{@"ok": @0, @"code": @1}],
        @[@"advertising result ok=1 code=0", @"advertising result", @{@"ok": @1, @"code": @0}],
        @[@"p2p phase phase=-1", @"p2p phase", @{@"phase": @(-1)}],
        @[@"p2p failure phase=5 site=123", @"p2p failure", @{@"phase": @5, @"site": @123}],
        @[@"incoming terminal reason=cancel_timeout", @"incoming terminal", @{@"reason": @"cancel_timeout"}],
        @[@"incoming frame error stage=waitingForUserConsent reason=protocol_other", @"incoming frame error", @{@"stage": @"waitingForUserConsent", @"reason": @"protocol_other"}],
        @[@"receive consent invalidID", @"receive consent invalidID", @{}],
        @[@"receive consent duplicate id=", @"receive consent duplicate", @{}],
        @[@"receive consent id=", @"receive consent", @{@"classPresent": @1, @"metadataValid": @0}],
        @[@"receive native create id=", @"receive native create", @{@"created": @1, @"hasNativeID": @0}],
        @[@"receive ask id=", @"receive ask", @{@"serverPresent": @1, @"queuePresent": @0}],
        @[@"receive queue-entry id=", @"receive queue-entry", @{@"state": @2, @"accepted": @0, @"askReady": @1, @"responded": @0, @"destinationPresent": @1}],
        @[@"receive completion id=", @"receive completion", @{@"state": @2, @"success": @0, @"hasError": @1}],
        @[@"receive call-returned id=", @"receive call-returned", @{@"state": @2}],
        @[@"receive update failed id=", @"receive update failed", @{@"state": @2, @"success": @0, @"errorCode": @(-5)}],
        @[@"receive ask invalid destination", @"receive ask invalid destination", @{@"state": @2}],
        @[@"receive server init", @"receive server init", @{@"captured": @1}],
        @[@"receive server activate", @"receive server activate", @{@"captured": @1}],
        @[@"receive hook install", @"receive hook install", @{@"classPresent": @1, @"fallbackInstalled": @1}],
        @[@"native receive response nativeID=", @"native receive response", @{@"accepted": @0, @"reason": @2}],
        @[@"receive duplicate native identifier rejected", @"receive duplicate native identifier rejected", @{}]
    ];
    NSString *fields = @" classPresent=1 metadataValid=0 created=1 hasNativeID=0 serverPresent=1 queuePresent=0 state=2 success=0 hasError=1 accepted=0 askReady=1 responded=0 destinationPresent=1 fallbackInstalled=1 reason=2 errorCode=-5 captured=1";
    for (NSArray *test in receiveTests) {
        NSString *line = [NSString stringWithFormat:@"AirQuick: %@%@%@ pin=4567 name=%@ path=/SECRET_PATH", test[0], [test[0] hasSuffix:@"="] ? uuid : @"", fields, secret];
        NSDictionary *record = AQDiagnosticRecord(@"sharingd", 1, line);
        assert([record[@"event"] isEqual:test[1]] && [record[@"values"] isEqual:test[2]]);
        assert(![JSON(record) containsString:uuid] && ![JSON(record) containsString:secret] && ![JSON(record) containsString:@"4567"] && ![JSON(record) containsString:@"SECRET_PATH"]);
    }
    for (NSString *bad in @[@"SECRET", @"input_output/SECRET", @"input_output.SECRET", @"input_output=SECRET", @"input_outputSECRET", @"\"input_output\""]) {
        NSString *line = [NSString stringWithFormat:@"AirQuick: incoming frame error stage=%@ reason=%@ pin=4567", bad, bad];
        assert([AQDiagnosticRecord(@"sharingd", 1, line)[@"values"] count] == 0);
    }
    assert(!AQDiagnosticRecord(@"sharingd", 1, @"AirQuick: incoming terminal reason=none stage=receivingFiles")[@"values"][@"stage"]);
    NSDictionary *bt = AQDiagnosticRecord(@"bluetoothd", 1, @"encryptionStatusChangedCb status=4803 address=12:34:56:ab:cd:ef pin=SECRET_PIN_4567");
    assert([bt[@"values"][@"status"] intValue] == 4803 && ![JSON(bt) containsString:@"12:34:56"] && ![JSON(bt) containsString:secret]);
    assert([AQDiagnosticRecord(@"bluetoothd", 1, @"Retrying the connection attempt reason 762")[@"event"] isEqual:@"retrying_connection"]);
    assert([AQDiagnosticRecord(@"bluetoothd", 1, @"Device disconnected without being ready reason 762")[@"values"][@"reason"] intValue] == 762);
    puts("Filter tests passed");
} return 0; }
