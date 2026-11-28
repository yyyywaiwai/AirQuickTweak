#import <Foundation/Foundation.h>
static Class capabilityNodeClass;
static NSDictionary<NSString *, id> *capabilityClasses;
static Class AQCapabilityClassFromString(NSString *name);
#define NSClassFromString AQCapabilityClassFromString
#import "../../diagnostics/Capability.m"
#undef NSClassFromString
#import <CoreFoundation/CoreFoundation.h>
#include <assert.h>

static BOOL invoked;
static Class AQCapabilityClassFromString(NSString *name) {
    id override = capabilityClasses[name];
    if (override) return override == NSNull.null ? Nil : override;
    return capabilityNodeClass && [name isEqual:@"SFAirDropNode"] ? capabilityNodeClass : NSClassFromString(name);
}
@interface UIViewController : NSObject
- (void)viewDidAppear:(BOOL)value;
- (void)viewDidDisappear:(BOOL)value;
@end
@implementation UIViewController
- (void)viewDidAppear:(BOOL)value { (void)value; invoked = YES; }
- (void)viewDidDisappear:(BOOL)value { (void)value; invoked = YES; }
@end
@interface SDShareSheetAirDropController : NSObject
- (void)send:(id)a to:(id)b itemPreviewData:(id)c requestSource:(id)d;
@end
@implementation SDShareSheetAirDropController
- (void)send:(id)a to:(id)b itemPreviewData:(id)c requestSource:(id)d { (void)a; (void)b; (void)c; (void)d; invoked = YES; }
@end
@interface SFAirDropBrowser : NSObject { id _people; }
- (void)start;
- (void)stop;
@end
@implementation SFAirDropBrowser
- (void)start { invoked = YES; }
- (void)stop { invoked = YES; }
@end
@interface SFAirDropNode : NSObject
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(CGImageRef)e fromShareSheet:(BOOL)f;
@end
@implementation SFAirDropNode
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(CGImageRef)e fromShareSheet:(BOOL)f { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; invoked = YES; }
@end
@interface AQCapabilityNode5 : NSObject @end
@implementation AQCapabilityNode5
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(CGImageRef)e { (void)a; (void)b; (void)c; (void)d; (void)e; invoked = YES; }
@end
@interface AQCapabilityBadNode5 : NSObject @end
@implementation AQCapabilityBadNode5
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(id)e { (void)a; (void)b; (void)c; (void)d; (void)e; invoked = YES; }
@end
@interface AQCapabilityBadSixGoodFive : AQCapabilityNode5 @end
@implementation AQCapabilityBadSixGoodFive
- (void)startSendForBundleID:(id)a sessionID:(id)b items:(id)c description:(id)d previewImage:(id)e fromShareSheet:(BOOL)f { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; invoked = YES; }
@end
@interface CRKConcreteSharingAirDropTransfer : NSObject
- (instancetype)initWithAutoAccept:(BOOL)a hideProgress:(BOOL)b senderName:(id)c previewImageData:(id)d bundleID:(id)e sourceBundleID:(id)f itemsDescription:(id)g fileURLs:(id)h resultHandler:(void (^)(void))i;
- (id)identifier;
- (id)manager;
- (id)transferInfoDictionary;
- (void)invalidate;
@end
@implementation CRKConcreteSharingAirDropTransfer
- (instancetype)initWithAutoAccept:(BOOL)a hideProgress:(BOOL)b senderName:(id)c previewImageData:(id)d bundleID:(id)e sourceBundleID:(id)f itemsDescription:(id)g fileURLs:(id)h resultHandler:(void (^)(void))i { (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; (void)g; (void)h; (void)i; invoked = YES; return self; }
- (id)identifier { invoked = YES; return nil; }
- (id)manager { invoked = YES; return nil; }
- (id)transferInfoDictionary { invoked = YES; return nil; }
- (void)invalidate { invoked = YES; }
@end
@interface SDAirDropClassroomTransferManager : NSObject
- (void)activate;
- (id)dispatchQueue;
- (void)updateTransferWithIdentifier:(id)a withState:(NSInteger)b information:(id)c completionHandler:(void (^)(void))d;
- (void)alertManager:(id)a acceptingTransferWithRecordID:(id)b withDestinationURL:(id)c shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)d;
- (void)alertManager:(id)a cancelingTransferWithRecordID:(id)b withFailureReason:(NSUInteger)c;
@end
@implementation SDAirDropClassroomTransferManager
- (void)activate { invoked = YES; }
- (id)dispatchQueue { invoked = YES; return nil; }
- (void)updateTransferWithIdentifier:(id)a withState:(NSInteger)b information:(id)c completionHandler:(void (^)(void))d { (void)a; (void)b; (void)c; (void)d; invoked = YES; }
- (void)alertManager:(id)a acceptingTransferWithRecordID:(id)b withDestinationURL:(id)c shouldExtractMediaFromPhotosBundlesForRecordID:(BOOL)d { (void)a; (void)b; (void)c; (void)d; invoked = YES; }
- (void)alertManager:(id)a cancelingTransferWithRecordID:(id)b withFailureReason:(NSUInteger)c { (void)a; (void)b; (void)c; invoked = YES; }
@end
@interface AQCapabilityLegacyInfo : NSObject @end
@implementation AQCapabilityLegacyInfo
- (void)setAutoAccept:(BOOL)value { (void)value; invoked = YES; }
- (void)setHideProgress:(BOOL)value { (void)value; invoked = YES; }
- (void)setSenderName:(id)value { (void)value; invoked = YES; }
- (void)setPreviewImageData:(id)value { (void)value; invoked = YES; }
- (void)setBundleID:(id)value { (void)value; invoked = YES; }
- (void)setFiles:(id)value { (void)value; invoked = YES; }
- (void)setSourceBundleIdentifier:(id)value { (void)value; invoked = YES; }
- (void)setItemsDescription:(id)value { (void)value; invoked = YES; }
- (id)dictionaryRepresentation { invoked = YES; return nil; }
@end
@interface AQCapabilityLegacyClient : NSObject @end
@implementation AQCapabilityLegacyClient
- (void)setDelegate:(id)value { (void)value; invoked = YES; }
- (void)activate { invoked = YES; }
- (void)invalidate { invoked = YES; }
- (void)updateTransferWithIdentifier:(id)a withState:(NSInteger)b information:(id)c completionHandler:(void (^)(void))d { (void)a; (void)b; (void)c; (void)d; invoked = YES; }
@end
@interface AQCapabilityFixture : NSObject
- (id)object:(id)value;
- (id)block:(void (^)(void))value;
- (void)wrongReturn:(id)value;
@end
@implementation AQCapabilityFixture
- (id)object:(id)value { invoked = YES; return value; }
- (id)block:(void (^)(void))value { (void)value; invoked = YES; return nil; }
- (void)wrongReturn:(id)value { (void)value; invoked = YES; }
@end

static NSUInteger AQReceiverMissing(void) {
    for (NSDictionary *record in AQDiagnosticCapabilities(@"consent"))
        if ([record[@"stage"] isEqual:@"receiver_api"]) return [record[@"missing"] unsignedIntegerValue];
    assert(!"receiver capability record missing");
    return NSNotFound;
}

int main(void) {
    @autoreleasepool {
        const char *object[] = {"@"}, *block[] = {"@?"};
        assert(AQMethodMatchesSignature(AQCapabilityFixture.class, @selector(object:), "@", object, 1));
        assert(!AQMethodMatchesSignature(AQCapabilityFixture.class, @selector(block:), "@", object, 1));
        assert(AQMethodMatchesSignature(AQCapabilityFixture.class, @selector(block:), "@", block, 1));
        assert(!AQMethodMatchesSignature(AQCapabilityFixture.class, @selector(object:), "@", block, 1));
        assert(!AQMethodMatchesSignature(AQCapabilityFixture.class, @selector(wrongReturn:), "@", object, 1));
        assert(!AQMethodMatchesSignature(AQCapabilityFixture.class, NSSelectorFromString(@"missing:"), "@", object, 1));
        assert(!AQMethodMatchesSignature(Nil, @selector(object:), "@", object, 1));
        assert(AQMethodMatches(AQCapabilityFixture.class, @selector(wrongReturn:), object, 1));
        assert(!AQMethodMatches(AQCapabilityFixture.class, @selector(object:), object, 1));
        assert(AQDiagnosticNetworkSymbols().count == 20);
        assert([NSSet setWithArray:AQDiagnosticNetworkSymbols()].count == 20);
        assert(AQDiagnosticCapabilities(@"invalid").count == 0);
        NSArray *records = AQDiagnosticCapabilities(@"consent");
        assert(records.count == 6);
        for (NSDictionary *record in records) {
            assert([record[@"event"] isEqual:@"capability"] && [record[@"phase"] isEqual:@"consent"]);
            assert(CFGetTypeID((__bridge CFTypeRef)record[@"available"]) == CFBooleanGetTypeID());
            assert([record[@"available"] boolValue] == ([record[@"missing"] integerValue] == 0));
            if ([@[@"view_lifecycle", @"controller_send", @"legacy_browser", @"receiver_api"] containsObject:record[@"stage"]]) assert([record[@"available"] boolValue]);
        }
        for (Class node in @[AQCapabilityNode5.class, AQCapabilityBadSixGoodFive.class, AQCapabilityBadNode5.class, NSObject.class]) {
            capabilityNodeClass = node;
            BOOL expected = node == AQCapabilityNode5.class || node == AQCapabilityBadSixGoodFive.class;
            for (NSDictionary *record in AQDiagnosticCapabilities(@"consent")) {
                if (![record[@"stage"] isEqual:@"legacy_browser"]) continue;
                assert([record[@"available"] boolValue] == expected);
                assert([record[@"missing"] unsignedIntegerValue] == (expected ? 0 : 1));
            }
        }
        capabilityNodeClass = Nil;
        capabilityClasses = @{@"CRKConcreteSharingAirDropTransfer": NSNull.null};
        NSUInteger unavailable = AQReceiverMissing();
        assert(unavailable > 0);
        NSMutableDictionary *legacy = [capabilityClasses mutableCopy];
        legacy[@"CRKAirDropTransferInfo"] = AQCapabilityLegacyInfo.class;
        legacy[@"SFAirDropClassroomTransferManager"] = AQCapabilityLegacyClient.class;
        capabilityClasses = legacy;
        assert(AQReceiverMissing() == 0);
        legacy[@"CRKConcreteSharingAirDropTransfer"] = NSObject.class;
        assert(AQReceiverMissing() > 0); // A present incompatible modern class never selects legacy.
        legacy[@"CRKConcreteSharingAirDropTransfer"] = NSNull.null;
        legacy[@"SDAirDropClassroomTransferManager"] = NSObject.class;
        assert(AQReceiverMissing() > 0);
        [legacy removeObjectForKey:@"SDAirDropClassroomTransferManager"];
        legacy[@"CRKAirDropTransferInfo"] = NSObject.class;
        assert(AQReceiverMissing() == unavailable);
        legacy[@"CRKAirDropTransferInfo"] = AQCapabilityLegacyInfo.class;
        legacy[@"SFAirDropClassroomTransferManager"] = NSObject.class;
        assert(AQReceiverMissing() == unavailable);
        [legacy removeObjectForKey:@"CRKConcreteSharingAirDropTransfer"];
        assert(AQReceiverMissing() == 0); // Compatible modern remains available even without legacy.
        capabilityClasses = nil;
        assert(!invoked);
        puts("DIAGNOSTIC CAPABILITY TESTS PASSED");
    }
}
