#import <Foundation/Foundation.h>
#import <Network/Network.h>

int AQAppFixtureInstall(void);
int AQAppFixtureInject(void);
NSString * _Nullable AQAppFixtureCheckEndpoint(nw_endpoint_t _Nonnull endpoint);

// Run in a short-lived standalone test process, before AQAppFixtureInstall.
// Private non-NULL objects intentionally remain alive at process exit if their
// ownership cannot be distinguished from a framework-owned reference.
NSString * _Nonnull AQAppFixtureOwnershipReport(void);
