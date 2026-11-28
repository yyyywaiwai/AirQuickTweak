#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
// YES means the UUID is synthetic; a nil device ID means it is unavailable.
// Safe on any thread. Known synthetic UUIDs remain tombstones for this process.
FOUNDATION_EXPORT BOOL AQModernLookupUUID(NSUUID *uuid, NSString * _Nullable __autoreleasing * _Nullable deviceID);
// Main queue only. Reserve the currently available UUID before starting a transfer.
FOUNDATION_EXPORT BOOL AQModernDiscoveryReserve(NSString *deviceID, NSUUID *uuid, NSString *transferID);
// The matching transfer may set a 4-digit ASCII PIN even after disappearance;
// nil releases its reservation. Stale transfer IDs leave newer state untouched.
FOUNDATION_EXPORT BOOL AQModernDiscoverySetPIN(NSString *deviceID, NSString *transferID, NSString * _Nullable pin);
// Must be called on main. No discovery is activated until installation succeeds.
FOUNDATION_EXPORT void AQModernDiscoverySetSelectionReady(BOOL ready);
// Call before any AirDrop browser is created. Managed native results are suppressed
// for the process lifetime; restarting AirDrop restores unmodified behavior.
FOUNDATION_EXPORT BOOL AQInstallModernDiscovery(void);
FOUNDATION_EXPORT BOOL AQModernDiscoverySetStatus(NSUUID *uuid, NSString *status);
NS_ASSUME_NONNULL_END
