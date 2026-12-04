#import "AQRootListController.h"
#import <Preferences/PSSpecifier.h>
#import <UIKit/UIKit.h>
#import <math.h>

#ifndef AQ_PACKAGE_VERSION
#define AQ_PACKAGE_VERSION ""
#endif

static UIFont *AQRoundedFont(CGFloat size, UIFontWeight weight) {
    UIFont *base = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *descriptor = [base.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    return descriptor ? [UIFont fontWithDescriptor:descriptor size:size] : base;
}

NSString *AQLocalizedString(NSString *key) {
    return [[NSBundle bundleForClass:AQRootListController.class] localizedStringForKey:key value:key table:@"Root"];
}

// Root.plist keeps the English strings. Localize them here so the result does not depend on which
// specifier fields Preferences.framework localizes on a given iOS version; a string that is already
// localized has no entry in the table and is returned unchanged.
static void AQLocalizeSpecifiers(NSArray<PSSpecifier *> *specifiers) {
    for (PSSpecifier *specifier in specifiers) {
        if (specifier.name.length > 0) {
            specifier.name = AQLocalizedString(specifier.name);
        }
        for (NSString *property in @[@"footerText", @"label", @"placeholder"]) {
            NSString *value = [specifier propertyForKey:property];
            if ([value isKindOfClass:NSString.class] && value.length > 0) {
                [specifier setProperty:AQLocalizedString(value) forKey:property];
            }
        }
    }
}

@interface AQRootListController ()
@property (nonatomic, strong) UIView *aqHeaderView;
@end

@implementation AQRootListController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        AQLocalizeSpecifiers(_specifiers);
    }
    return _specifiers;
}

- (void)openGitHub:(PSSpecifier *)specifier {
    NSURL *url = [NSURL URLWithString:@"https://github.com/yyyywaiwai/AirQuickTweak"];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.aqHeaderView = [self aq_buildHeaderView];
    self.table.tableHeaderView = self.aqHeaderView;
    [self aq_layoutHeaderView];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self aq_layoutHeaderView];
}

- (NSString *)aq_versionString {
    NSString *compiled = @AQ_PACKAGE_VERSION;
    if (compiled.length > 0) {
        return [@"v" stringByAppendingString:compiled];
    }
    NSString *bundleVersion = [[NSBundle bundleForClass:self.class] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if ([bundleVersion isKindOfClass:NSString.class] && bundleVersion.length > 0) {
        return [@"v" stringByAppendingString:bundleVersion];
    }
    return @"";
}

- (UIView *)aq_buildHeaderView {
    UIView *header = [[UIView alloc] initWithFrame:CGRectZero];
    header.backgroundColor = UIColor.clearColor;

    NSBundle *bundle = [NSBundle bundleForClass:self.class];
    UIImage *iconImage = [UIImage imageNamed:@"HeaderIcon" inBundle:bundle compatibleWithTraitCollection:self.traitCollection];
    UIImageView *iconView = [[UIImageView alloc] initWithImage:iconImage];
    iconView.translatesAutoresizingMaskIntoConstraints = NO;
    iconView.contentMode = UIViewContentModeScaleAspectFit;
    iconView.layer.shadowColor = UIColor.blackColor.CGColor;
    iconView.layer.shadowOpacity = 0.18f;
    iconView.layer.shadowRadius = 8.0;
    iconView.layer.shadowOffset = CGSizeMake(0.0, 3.0);

    UILabel *titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLabel.text = @"AirQuick";
    titleLabel.font = AQRoundedFont(30.0, UIFontWeightBold);
    titleLabel.textColor = UIColor.labelColor;
    titleLabel.textAlignment = NSTextAlignmentCenter;
    titleLabel.numberOfLines = 1;

    NSString *version = [self aq_versionString];
    NSString *subtitle = version.length > 0 ? [version stringByAppendingString:@"  \u00B7  by yyyywaiwai"] : @"by yyyywaiwai";
    UILabel *subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    subtitleLabel.text = subtitle;
    subtitleLabel.font = AQRoundedFont(15.0, UIFontWeightMedium);
    subtitleLabel.textColor = UIColor.secondaryLabelColor;
    subtitleLabel.textAlignment = NSTextAlignmentCenter;
    subtitleLabel.numberOfLines = 1;
    subtitleLabel.adjustsFontSizeToFitWidth = YES;
    subtitleLabel.minimumScaleFactor = 0.8;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[iconView, titleLabel, subtitleLabel]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 4.0;
    [stack setCustomSpacing:14.0 afterView:iconView];
    [header addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [iconView.widthAnchor constraintEqualToConstant:76.0],
        [iconView.heightAnchor constraintEqualToConstant:76.0],
        [stack.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [stack.leadingAnchor constraintGreaterThanOrEqualToAnchor:header.leadingAnchor constant:20.0],
        [stack.trailingAnchor constraintLessThanOrEqualToAnchor:header.trailingAnchor constant:-20.0],
        [stack.topAnchor constraintEqualToAnchor:header.topAnchor constant:16.0],
        [stack.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-22.0],
    ]];

    return header;
}

- (void)aq_layoutHeaderView {
    UIView *header = self.table.tableHeaderView;
    if (!header) return;
    CGFloat width = CGRectGetWidth(self.table.bounds);
    if (width <= 0.0) return;

    CGSize target = CGSizeMake(width, UILayoutFittingCompressedSize.height);
    CGSize fitted = [header systemLayoutSizeFittingSize:target
                          withHorizontalFittingPriority:UILayoutPriorityRequired
                                verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    CGFloat height = ceil(fitted.height);
    if (fabs(CGRectGetWidth(header.frame) - width) > 0.5 ||
        fabs(CGRectGetHeight(header.frame) - height) > 0.5) {
        header.frame = CGRectMake(0.0, 0.0, width, height);
        self.table.tableHeaderView = header;
    }
}

@end
