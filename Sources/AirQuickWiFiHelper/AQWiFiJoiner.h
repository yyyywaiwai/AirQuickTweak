#import <Foundation/Foundation.h>
@interface AQWiFiJoiner : NSObject
- (BOOL)join:(NSDictionary *)request lease:(int)fd;
- (void)restore;
@end
