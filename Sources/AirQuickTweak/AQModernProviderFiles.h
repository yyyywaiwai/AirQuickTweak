#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// Validates the native itemData shape before extracting every attachment.
FOUNDATION_EXPORT NSArray<NSItemProvider *> * _Nullable AQModernProvidersFromItemData(id _Nullable itemData);

// Main-thread confined. Retain until completion; cleanup after the transfer finishes.
// Prefers file representations; a single HTTP(S) URL or plain string is also supported. Timeout: 30 s.
// Staging is limited to 4 GiB total and keeps at least 64 MiB of free disk space.
@interface AQModernProviderFiles : NSObject
- (instancetype)initWithProviders:(NSArray<NSItemProvider *> *)providers
                       completion:(void (^)(NSArray<NSURL *> * _Nullable urls, NSString * _Nullable text, NSError * _Nullable error))completion;
- (void)start;
- (void)cancel;
- (void)cleanup;
@end
NS_ASSUME_NONNULL_END
