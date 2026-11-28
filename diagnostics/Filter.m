#import "Filter.h"
#import <CoreFoundation/CoreFoundation.h>
#import <errno.h>
#import <stdlib.h>

static BOOL AQMatch(NSString *value, NSString *pattern) {
    if (![value isKindOfClass:NSString.class]) return NO;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:[@"\\A(?:" stringByAppendingFormat:@"%@)\\z", pattern] options:0 error:nil];
    return [regex firstMatchInString:value options:0 range:NSMakeRange(0, value.length)] != nil;
}

static NSDictionary *AQSchema(void) {
    static NSDictionary *schema;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        schema = @{
          @"environment": @{@"model": @"iPhone[0-9]+,[0-9]+", @"os": @"[0-9]+(?:\\.[0-9]+){0,2}", @"build": @"[0-9]{1,3}[A-Z][0-9A-Za-z]{1,12}", @"arch": @"arm64e?", @"version": @"0\\.(?:1\\.0|2\\.[01234])", @"rootlessLayoutPresent": @"bool"},
          @"package": @{@"id": @"(?:com\\.yyyywaiwai\\.airquick(?:\\.diagnostics)?|dev\\.airquick)", @"version": @"[0-9A-Za-z.+:~_-]{1,64}", @"architecture": @"(?:iphoneos-arm64|iphoneos-arm|all)", @"present": @"bool", @"installed": @"bool"},
          @"image": @{@"name": @"(?:AirQuick\\.dylib|AirQuickCore)", @"loaded": @"bool", @"statSucceeded": @"bool", @"sha256": @"(?:[0-9a-fA-F]{64}|unavailable)", @"hashSource": @"disk"},
          @"framework": @{@"phase": @"phase", @"name": @"(?:ClassroomKit|ClassKit|Sharing|Network|Combine|UIKitCore)", @"loaded": @"bool"},
          @"class": @{@"name": @"class", @"present": @"bool", @"owner": @"owner", @"phase": @"phase"},
          @"method": @{@"class": @"class", @"selector": @"selector", @"present": @"bool", @"encoding": @"encoding", @"arguments": @"int", @"owner": @"owner", @"phase": @"phase"},
          @"symbol": @{@"name": @"symbol", @"present": @"bool", @"owner": @"owner", @"phase": @"phase"},
          @"mode": @{@"type": @"class", @"value": @"(?:Everyone|other|missing)", @"synchronized": @"bool", @"elapsedMs": @"int", @"bridgePresent": @"bool"},
          @"ui": @{@"class": @"class", @"navigationClass": @"class", @"requestSelector": @"bool", @"encoding": @"encoding", @"main": @"bool", @"phase": @"phase"},
          @"capability": @{@"phase": @"phase", @"stage": @"(?:view_lifecycle|subject_symbol|network_symbols|receiver_api|controller_send|legacy_browser)", @"available": @"bool", @"missing": @"int"},
          @"devices": @{@"count": @"int"},
          @"transfer": @{@"localToken": @"t[1-9][0-9]{0,8}", @"direction": @"(?:incoming|outgoing|other)", @"state": @"(?:connecting|waiting|sending|receiving|awaitingConsent|awaiting_consent|awaitingAcceptance|transferring|complete|completed|failed|cancelled|consent|finished|rejected|other)", @"progressPermille": @"permille"},
          @"heartbeat": @{}, @"snapshot_error": @{@"reason": @"(?:preferences_timeout|preferences_pending|exception|image_read|package_status_unreadable)"}
        };
    });
    return schema;
}

static id AQValid(id value, NSString *kind) {
    if ([kind isEqual:@"int"] || [kind isEqual:@"bool"] || [kind isEqual:@"permille"]) {
        if (![value isKindOfClass:NSNumber.class]) return nil;
        BOOL isBool = CFGetTypeID((__bridge CFTypeRef)value) == CFBooleanGetTypeID();
        if ([kind isEqual:@"bool"]) {
            if (isBool) return value;
            if (!CFNumberIsFloatType((__bridge CFNumberRef)value) && ([value compare:@0] == NSOrderedSame || [value compare:@1] == NSOrderedSame)) return @([value boolValue]);
            return nil;
        }
        if (isBool || CFNumberIsFloatType((__bridge CFNumberRef)value) || [value compare:@0] == NSOrderedAscending || [value compare:@(LLONG_MAX)] == NSOrderedDescending) return nil;
        if ([kind isEqual:@"permille"] && [value compare:@1000] == NSOrderedDescending) return nil;
        return value;
    }
    static NSDictionary *formats;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ formats = @{
        @"phase": @"(?:initial|periodic|consent)", @"class": @"[A-Za-z_][A-Za-z0-9_$\\.]{0,191}", @"owner": @"[A-Za-z_][A-Za-z0-9_.+-]{0,127}",
        @"selector": @"[A-Za-z_][A-Za-z0-9_:]{0,191}", @"encoding": @"[A-Za-z0-9_@#:\\[\\]{}()\\^?*\"=.+\\-]{1,512}",
        @"symbol": @"(?:nw_[A-Za-z0-9_]{1,120}|MSHookFunction|\\$s7Combine18PassthroughSubjectC4sendyyxF)"}; });
    if (![value isKindOfClass:NSString.class]) return nil;
    NSRegularExpression *uuid = [NSRegularExpression regularExpressionWithPattern:@"[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}" options:0 error:nil];
    if ([uuid firstMatchInString:value options:0 range:NSMakeRange(0, [value length])]) return nil;
    return AQMatch(value, formats[kind] ?: kind) ? value : nil;
}

static NSDictionary *AQNumbers(NSString *message, NSSet *allowed, BOOL bluetooth) {
    NSString *pattern = bluetooth ? @"\\b(status|code|reason|linkReady)\\s*(?:[=:]\\s*|\\s+)(-?\\d+)(?![\\w.])" : @"\\b([A-Za-z][A-Za-z0-9_]*)\\s*[=:]\\s*(-?\\d+)(?![\\w.])";
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern options:bluetooth ? NSRegularExpressionCaseInsensitive : 0 error:nil];
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSTextCheckingResult *match in [regex matchesInString:message options:0 range:NSMakeRange(0, message.length)]) {
        NSString *key = [message substringWithRange:[match rangeAtIndex:1]];
        if (bluetooth) key = key.lowercaseString;
        if (!bluetooth && ![allowed containsObject:key]) continue;
        NSString *number = [message substringWithRange:[match rangeAtIndex:2]];
        const char *bytes = number.UTF8String;
        char *end = NULL;
        errno = 0;
        long long value = strtoll(bytes, &end, 10);
        if (errno != ERANGE && end && *end == 0) result[key] = @(value);
    }
    return result;
}

NSDictionary *AQDiagnosticRecord(NSString *process, NSInteger pid, NSString *message) {
    if (![@[@"AirDrop", @"sharingd", @"bluetoothd"] containsObject:process] || pid < 0 || ![message isKindOfClass:NSString.class]) return nil;
    message = [message stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSMutableDictionary *result = [@{@"process": process, @"pid": @(pid)} mutableCopy];
    if ([message hasPrefix:@"AirQuickDiagnostics:"]) {
        NSString *payload = [[message substringFromIndex:@"AirQuickDiagnostics:".length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSData *data = [payload dataUsingEncoding:NSUTF8StringEncoding];
        if (!data) return nil;
        id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![object isKindOfClass:NSDictionary.class] || ![object[@"event"] isKindOfClass:NSString.class]) return nil;
        NSString *event = object[@"event"];
        NSDictionary *fields = AQSchema()[event];
        if (!fields) return nil;
        result[@"source"] = @"diagnostic"; result[@"event"] = event;
        id seq = AQValid(object[@"seq"], @"int"); if (seq) result[@"seq"] = seq;
        for (NSString *key in fields) { id value = AQValid(object[key], fields[key]); if (value) result[key] = value; }
        return result;
    }
    static NSSet *bleEvents, *bleKeys, *incomingReasons, *incomingStages;
    static NSArray *airquick, *bluetooth;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bleEvents = [NSSet setWithArray:[@"advertising_started cb_characteristics cb_connect cb_connect_request cb_disconnect cb_read cb_services central_state gatt_client gatt_discovery_complete gatt_fetch gatt_filtered_request gatt_hash gatt_missing_characteristic gatt_parse gatt_parsed gatt_prereq gatt_queued gatt_read_complete gatt_service_added gatt_service_matches gatt_slot gatt_unfiltered_request gatt_unfiltered_result header header_bloom l2cap_cache l2cap_fetch l2cap_flags l2cap_open l2cap_open_start l2cap_reply pcp pcp_hash peripheral_state scan_callback scan_snapshot scan_start sdk_log_filter" componentsSeparatedByString:@" "]];
        bleKeys = [NSSet setWithArray:[@"ok code state authorization scanning count fef3 fef3_count data_key fef3_data fef3_data_count data_length length slots slot present match valid version fast psm_nonzero extended usable timeout framed command strategy min enabled refactor gate requested_match uuid_length" componentsSeparatedByString:@" "]];
        incomingReasons = [NSSet setWithArray:[@"none other ukey2 input_output cancel_user_rejected cancel_user_canceled cancel_no_space cancel_unsupported cancel_timeout missing_connection_endpoint missing_client_init missing_client_finish missing_client_public_key missing_paired_encryption missing_paired_result missing_introduction missing_response_status missing_payload_header missing_payload_chunk missing_payload_size missing_field_other transfer_interrupted packet_length payload_size payload_count payload_chunk payload_truncated authentication encrypted_message decryption file_metadata file_count text_size file_before_consent file_size_changed file_size_overrun file_truncated url_payload url_metadata mixed_content bytes_payload response_status endpoint_length endpoint_encoding p256_coordinates sequence_exhausted encryption_state encryption_failed unexpected_frame sequence_mismatch unknown_file_payload file_offset protocol_other" componentsSeparatedByString:@" "]];
        incomingStages = [NSSet setWithArray:[@"initial receivedConnectionRequest sentUkeyServerInit receivedUkeyClientFinish sentConnectionResponse sentPairedKeyResult receivedPairedKeyResult waitingForUserConsent receivingFiles disconnected" componentsSeparatedByString:@" "]];
        airquick = @[
          @[@"p2p phase", @"p2p phase", @[@"phase"]],
          @[@"p2p failure", @"p2p failure", @[@"phase", @"site"]],
          @[@"available-nodes handler signature unavailable", @"available-nodes handler signature unavailable", @[]],
          @[@"receive duplicate native identifier rejected", @"receive duplicate native identifier rejected", @[]],
          @[@"modern selection was not on main; discarded", @"modern selection was not on main; discarded", @[]],
          @[@"modern browser state handler registrations", @"modern browser state handler", @[@"registrations"]],
          @[@"transfer handler signature unavailable", @"transfer handler signature unavailable", @[]],
          @[@"controller send gate preflight failed", @"controller send gate preflight failed", @[]],
          @[@"AirDrop browser classes unavailable", @"AirDrop browser classes unavailable", @[]],
          @[@"native receive manager unavailable", @"native receive manager unavailable", @[]],
          @[@"native sharing classes unavailable", @"native sharing classes unavailable", @[]],
          @[@"native receive response nativeID=", @"native receive response", @[@"accepted", @"reason"]],
          @[@"modern terminal decoration failed", @"modern terminal decoration failed", @[]],
          @[@"modern appearance was not on main", @"modern appearance was not on main", @[]],
          @[@"native receive cancel too-late=1", @"native receive cancel too-late", @[]],
          @[@"receive ask invalid destination", @"receive ask invalid destination", @[@"state"]],
          @[@"unsupported or unreadable items", @"unsupported or unreadable items", @[]],
          @[@"node send gate preflight failed", @"node send gate preflight failed", @[]],
          @[@"modern browser queue registered", @"modern browser queue registered", @[]],
          @[@"receive invalidate-before id=", @"receive invalidate-before", @[]],
          @[@"receive invalidate-after id=", @"receive invalidate-after", @[]],
          @[@"outgoing native node cancel", @"outgoing native node cancel", @[@"first"]],
          @[@"receive consent invalidID", @"receive consent invalidID", @[]],
          @[@"receive consent duplicate", @"receive consent duplicate", @[]],
          @[@"receive native create id=", @"receive native create", @[@"created", @"hasNativeID"]],
          @[@"receive call-returned id=", @"receive call-returned", @[@"state"]],
          @[@"receive update failed id=", @"receive update failed", @[@"errorCode", @"state", @"success"]],
          @[@"modern item request start", @"modern item request start", @[]],
          @[@"stale synthetic selection", @"stale synthetic selection", @[]],
          @[@"receive queue-entry id=", @"receive queue-entry", @[@"state", @"accepted", @"askReady", @"responded", @"destinationPresent"]],
          @[@"receive server activate", @"receive server activate", @[@"captured"]],
          @[@"selection route=subject", @"selection route=subject", @[@"consumed", @"enabled", @"main"]],
          @[@"receive completion id=", @"receive completion", @[@"hasError", @"state", @"success"]],
          @[@"modern terminal state=", @"modern terminal", @[@"cancelled", @"state"]],
          @[@"modern item providers=", @"modern item providers", @[@"providers"]],
          @[@"outgoing event state=", @"outgoing event", @[@"active", @"tracked"]],
          @[@"modern browser cancel", @"modern browser cancel", @[]],
          @[@"receive hook install", @"receive hook install", @[@"classPresent", @"fallbackInstalled"]],
          @[@"controller send gate", @"controller send gate", @[@"installed"]],
          @[@"modern browser state", @"modern browser", @[@"state"]],
          @[@"modern browser start", @"modern browser start", @[]],
          @[@"receive consent id=", @"receive consent", @[@"classPresent", @"metadataValid"]],
          @[@"receive server init", @"receive server init", @[@"captured"]],
          @[@"modern disappearing", @"modern disappearing", @[@"dismissing", @"main", @"moving", @"parent"]],
          @[@"outgoing selection", @"outgoing selection", @[@"active", @"busy", @"known"]],
          @[@"modern send start", @"modern send start", @[@"items", @"text"]],
          @[@"modern discovery", @"modern discovery", @[@"candidates", @"ready", @"running"]],
          @[@"receive ask id=", @"receive ask", @[@"queuePresent", @"serverPresent"]],
          @[@"node send gate", @"node send gate", @[@"installed"]],
          @[@"item request", @"item request", @[@"callback", @"origin", @"phase", @"present"]],
          @[@"receive mode", @"receive mode", @[@"enabled"]],
          @[@"item cache", @"item cache", @[@"attachment", @"category", @"inspectable", @"match", @"metadata", @"previews", @"promise", @"ready", @"thumbnail", @"type"]],
          @[@"backend", @"backend", @[@"available", @"p2p_requested"]],
          @[@"discovery result", @"discovery result", @[@"ok", @"code"]],
          @[@"advertising result", @"advertising result", @[@"ok", @"code"]],
        ];
        bluetooth = @[@[@"encryptionStatusChangedCb", @"encryption_status"], @[@"TS_LE_EncryptionCompleteCb", @"encryption_complete"], @[@"LE_ReadRemoteVersionInformationComplete", @"remote_version_complete"], @[@"linkReady", @"link_ready"], @[@"Device disconnected without being ready", @"disconnected_before_ready"], @[@"Retrying connection", @"retrying_connection"], @[@"Retrying the connection attempt", @"retrying_connection"], @[@"Outgoing LE Connection complete", @"outgoing_le_complete"]];
    });
    if ([message hasPrefix:@"AQBLE-DIAG:"]) {
        NSString *rest = [message substringFromIndex:@"AQBLE-DIAG:".length];
        NSString *event = [rest componentsSeparatedByString:@" "].firstObject;
        if (![bleEvents containsObject:event]) return nil;
        [result addEntriesFromDictionary:@{@"source": @"ble", @"event": event, @"values": AQNumbers(rest, bleKeys, NO)}]; return result;
    }
    if ([message hasPrefix:@"AirQuick:"]) {
        NSString *rest = [[message substringFromIndex:@"AirQuick:".length] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        NSString *incomingEvent = [rest hasPrefix:@"incoming terminal "] ? @"incoming terminal" : [rest hasPrefix:@"incoming frame error "] ? @"incoming frame error" : nil;
        if (incomingEvent) {
            NSMutableDictionary *values = [NSMutableDictionary dictionary];
            for (NSString *token in [rest componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]) {
                NSArray *parts = [token componentsSeparatedByString:@"="];
                if (parts.count != 2) continue;
                if ([parts[0] isEqual:@"reason"] && [incomingReasons containsObject:parts[1]]) values[@"reason"] = parts[1];
                if ([incomingEvent isEqual:@"incoming frame error"] && [parts[0] isEqual:@"stage"] && [incomingStages containsObject:parts[1]]) values[@"stage"] = parts[1];
            }
            [result addEntriesFromDictionary:@{@"source": @"airquick", @"event": incomingEvent, @"values": values}]; return result;
        }
        for (NSArray *item in airquick) {
            NSString *start = item[0];
            if ([rest isEqual:start] || [rest hasPrefix:[start stringByAppendingString:@" "]] || ([start hasSuffix:@"="] && [rest hasPrefix:start]) || ([start isEqual:@"modern browser state"] && [rest hasPrefix:[start stringByAppendingString:@"="]])) {
                [result addEntriesFromDictionary:@{@"source": @"airquick", @"event": item[1], @"values": AQNumbers(rest, [NSSet setWithArray:item[2]], NO)}]; return result;
            }
        }
    }
    if ([process isEqual:@"bluetoothd"]) for (NSArray *item in bluetooth) {
        if ([message containsString:item[0]]) { [result addEntriesFromDictionary:@{@"source": @"bluetooth", @"event": item[1], @"values": AQNumbers(message, nil, YES)}]; return result; }
    }
    return nil;
}
