#import "AQLicenseTextController.h"
#import "AQLicenseFiles.h"
#import "AQRootListController.h"
#import <Preferences/PSSpecifier.h>

NSString *const AQLicensePathKey = @"AQLicensePath";
NSString *const AQLicenseTitleKey = @"AQLicenseTitle";

@implementation AQLicenseTextController

- (void)viewDidLoad {
    [super viewDidLoad];

    NSString *title = [self.specifier propertyForKey:AQLicenseTitleKey];
    if ([title isKindOfClass:NSString.class]) {
        self.title = title;
    }
    NSString *path = [self.specifier propertyForKey:AQLicensePathKey];
    NSString *text = [path isKindOfClass:NSString.class] ? AQLicenseTextAtPath(path) : nil;

    self.view.backgroundColor = UIColor.systemBackgroundColor;

    UITextView *textView = [[UITextView alloc] initWithFrame:self.view.bounds];
    textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    textView.editable = NO;
    textView.selectable = YES;
    textView.dataDetectorTypes = UIDataDetectorTypeNone;
    textView.alwaysBounceVertical = YES;
    textView.backgroundColor = UIColor.systemBackgroundColor;
    textView.textColor = UIColor.labelColor;
    textView.font = [UIFont monospacedSystemFontOfSize:12.0 weight:UIFontWeightRegular];
    textView.textContainerInset = UIEdgeInsetsMake(16.0, 16.0, 16.0, 16.0);
    textView.textContainer.lineFragmentPadding = 0.0;
    textView.text = text ?: AQLocalizedString(@"This file could not be read.");
    [self.view addSubview:textView];
}

@end
