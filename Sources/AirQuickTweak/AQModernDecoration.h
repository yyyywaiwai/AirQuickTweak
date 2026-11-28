#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Internal transfer states only; no private Apple Swift enum ABI.
typedef NS_ENUM(NSUInteger, AQModernDecorationState) {
    AQModernDecorationWaiting,
    AQModernDecorationSending,
    AQModernDecorationSent,
    AQModernDecorationCancelled,
    AQModernDecorationFailed,
    AQModernDecorationPreparing,
};
// Main thread only. Returns NO unless exactly one supported child picker is found.
FOUNDATION_EXPORT BOOL AQModernRenderDecoration(id controller, NSUUID *uuid, AQModernDecorationState state,
                              double progress, NSString * _Nullable failure, NSString * _Nullable debug);
FOUNDATION_EXPORT void AQModernClearDecorations(id controller);
FOUNDATION_EXPORT void AQModernSetCancelHandler(void (*handler)(void *, void *));
NS_ASSUME_NONNULL_END
