#import <Foundation/Foundation.h>
// Returns YES only after the public Combine UUID subject entry point is hooked.
FOUNDATION_EXPORT BOOL AQInstallSubjectSelection(BOOL (^handler)(NSUUID *uuid));
