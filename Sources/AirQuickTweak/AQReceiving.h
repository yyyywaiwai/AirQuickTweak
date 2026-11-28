#import <Foundation/Foundation.h>

// Experimental integration; call only when Quick Share receive mode is enabled.
FOUNDATION_EXPORT void AQStartReceiving(void);
FOUNDATION_EXPORT void AQStopReceiving(void);
FOUNDATION_EXPORT void AQRefreshReceivingIdentity(void);
