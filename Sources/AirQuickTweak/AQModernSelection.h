#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Install the session-scoped, signature-checked shared-item request bridge.
FOUNDATION_EXPORT BOOL AQModernInstallItemRequestObservation(Class _Nullable navigation);
// Main-thread only; begin/end bracket one visible picker session.
FOUNDATION_EXPORT void AQModernItemCacheBegin(id _Nullable navigation);
FOUNDATION_EXPORT void AQModernItemCacheEnd(id _Nullable navigation);
// Main thread only. A successful request calls completion at most once on the main queue.
FOUNDATION_EXPORT BOOL AQModernRequestItemData(id _Nullable controller, void (^ _Nullable completion)(id _Nullable itemData));
NS_ASSUME_NONNULL_END
