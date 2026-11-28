#import "Capability.h"
#import "../Sources/AirQuickTweak/AQHookSignature.h"
#import "../Sources/AirQuickTweak/AQReceivingLegacy.h"
#import <CoreGraphics/CoreGraphics.h>
#import <dlfcn.h>

NSArray<NSString *> *AQDiagnosticNetworkSymbols(void) {
    return @[@"MSHookFunction", @"nw_browser_set_queue", @"nw_browser_set_browse_results_changed_handler",
             @"nw_browser_set_state_changed_handler", @"nw_browser_start", @"nw_browser_cancel",
             @"nw_browser_copy_browse_descriptor", @"nw_browse_descriptor_get_type",
             @"nw_browse_descriptor_get_application_service_name", @"nw_endpoint_create_application_service",
             @"nw_browse_result_create", @"nw_txt_record_create_dictionary", @"nw_txt_record_set_key",
             @"nw_endpoint_set_txt_record", @"nw_browse_result_set_txt_record_object", @"nw_endpoint_set_device_name",
             @"nw_endpoint_set_device_model", @"nw_browse_result_copy_endpoint", @"nw_endpoint_get_type",
             @"nw_endpoint_get_service_identifier"];
}

static NSDictionary *AQCapability(NSString *phase, NSString *stage, NSUInteger missing) {
    return @{ @"event": @"capability", @"phase": phase, @"stage": stage,
              @"available": missing == 0 ? @YES : @NO, @"missing": @(missing) };
}

NSArray<NSDictionary *> *AQDiagnosticCapabilities(NSString *phase) {
    if (![@[@"initial", @"periodic", @"consent"] containsObject:phase ?: @""]) return @[];
    NSMutableArray *records = [NSMutableArray array];
    const char *boolArg[] = {@encode(BOOL)};
    Class view = NSClassFromString(@"UIViewController");
    NSUInteger missing = !AQMethodMatches(view, @selector(viewDidAppear:), boolArg, 1) +
                         !AQMethodMatches(view, @selector(viewDidDisappear:), boolArg, 1);
    [records addObject:AQCapability(phase, @"view_lifecycle", missing)];
    missing = dlsym(RTLD_DEFAULT, "$s7Combine18PassthroughSubjectC4sendyyxF") == NULL;
    [records addObject:AQCapability(phase, @"subject_symbol", missing)];
    missing = 0;
    for (NSString *name in AQDiagnosticNetworkSymbols()) if (!dlsym(RTLD_DEFAULT, name.UTF8String)) missing++;
    [records addObject:AQCapability(phase, @"network_symbols", missing)];
    const char *objects[] = {"@", "@", "@", "@"};
    Class controller = NSClassFromString(@"SDShareSheetAirDropController");
    missing = !AQMethodMatches(controller, NSSelectorFromString(@"send:to:itemPreviewData:requestSource:"), objects, 4);
    [records addObject:AQCapability(phase, @"controller_send", missing)];
    Class browser = NSClassFromString(@"SFAirDropBrowser"), node = NSClassFromString(@"SFAirDropNode");
    const char *nodeArgs[] = {"@", "@", "@", "@", @encode(CGImageRef), @encode(BOOL)};
    missing = (browser == Nil) + (node == Nil) + !(browser && class_getInstanceVariable(browser, "_people")) +
              !(AQMethodMatches(node, NSSelectorFromString(@"startSendForBundleID:sessionID:items:description:previewImage:fromShareSheet:"), nodeArgs, 6) ||
                AQMethodMatches(node, NSSelectorFromString(@"startSendForBundleID:sessionID:items:description:previewImage:"), nodeArgs, 5)) +
              !AQMethodMatches(browser, @selector(start), NULL, 0) + !AQMethodMatches(browser, @selector(stop), NULL, 0);
    [records addObject:AQCapability(phase, @"legacy_browser", missing)];

    Class transfer = NSClassFromString(@"CRKConcreteSharingAirDropTransfer");
    Class manager = NSClassFromString(@"SDAirDropClassroomTransferManager");
    const char *initArgs[] = {@encode(BOOL), @encode(BOOL), "@", "@", "@", "@", "@", "@", "@?"};
    const char *updateArgs[] = {"@", @encode(NSInteger), "@", "@?"};
    const char *acceptArgs[] = {"@", "@", "@", @encode(BOOL)};
    const char *cancelArgs[] = {"@", "@", @encode(NSUInteger)};
    NSUInteger transferMissing = (transfer == Nil) +
        !AQMethodMatchesSignature(transfer, NSSelectorFromString(@"initWithAutoAccept:hideProgress:senderName:previewImageData:bundleID:sourceBundleID:itemsDescription:fileURLs:resultHandler:"), "@", initArgs, 9) +
        !AQMethodMatchesSignature(transfer, @selector(identifier), "@", NULL, 0) +
        !AQMethodMatchesSignature(transfer, @selector(manager), "@", NULL, 0) +
        !AQMethodMatchesSignature(transfer, @selector(transferInfoDictionary), "@", NULL, 0) +
        !AQMethodMatches(transfer, @selector(invalidate), NULL, 0);
    if (!transfer && AQReceivingLegacyClassesMatch(NSClassFromString(@"CRKAirDropTransferInfo"), NSClassFromString(@"SFAirDropClassroomTransferManager"))) transferMissing = 0;
    missing = transferMissing + (manager == Nil) +
        !AQMethodMatchesSignature(manager, @selector(init), "@", NULL, 0) +
        !AQMethodMatches(manager, @selector(activate), NULL, 0) +
        !AQMethodMatchesSignature(manager, @selector(dispatchQueue), "@", NULL, 0) +
        !AQMethodMatchesSignature(manager, NSSelectorFromString(@"updateTransferWithIdentifier:withState:information:completionHandler:"), "v", updateArgs, 4) +
        !AQMethodMatchesSignature(manager, NSSelectorFromString(@"alertManager:acceptingTransferWithRecordID:withDestinationURL:shouldExtractMediaFromPhotosBundlesForRecordID:"), "v", acceptArgs, 4) +
        !AQMethodMatchesSignature(manager, NSSelectorFromString(@"alertManager:cancelingTransferWithRecordID:withFailureReason:"), "v", cancelArgs, 3);
    [records addObject:AQCapability(phase, @"receiver_api", missing)];
    return records;
}
