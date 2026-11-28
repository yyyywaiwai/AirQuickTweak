#import <Foundation/Foundation.h>
#import <sys/types.h>

NS_ASSUME_NONNULL_BEGIN
NSDictionary * _Nullable AQReadDiagnosticStatus(void);
NSURL * _Nullable AQExportDiagnosticReport(NSError * _Nullable * _Nullable error);
#ifdef AQ_REPORT_TEST
void AQReportTestConfigure(NSString *directory, NSString *temporaryRoot, uid_t owner);
#endif
NS_ASSUME_NONNULL_END
