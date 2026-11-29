#import "AQLicensesListController.h"
#import "AQLicenseFiles.h"
#import "AQLicenseTextController.h"
#import "AQRootListController.h"
#import <Preferences/PSSpecifier.h>

// Used when the directory derived from the bundle location has no license files.
static NSString *const AQLicenseFallbackDirectory = @"/var/jb/usr/share/doc/com.yyyywaiwai.airquick";

@implementation AQLicensesListController

- (NSMutableArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self aq_buildSpecifiers];
    }
    return _specifiers;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = AQLocalizedString(@"Licenses");
}

- (NSMutableArray *)aq_buildSpecifiers {
    NSString *bundlePath = [NSBundle bundleForClass:self.class].bundlePath;
    NSArray<AQLicenseFile *> *files = AQLicenseFilesInDirectory(AQLicenseDirectoryForBundlePath(bundlePath));
    if (files.count == 0) {
        files = AQLicenseFilesInDirectory(AQLicenseFallbackDirectory);
    }

    NSMutableArray *specifiers = [NSMutableArray array];
    if (files.count == 0) {
        [specifiers addObject:[self aq_groupWithIdentifier:@"AQLicensesMissingGroup"
                                                      name:nil
                                                    footer:AQLocalizedString(@"License files were not found. Reinstall the package to restore them.")]];
        return specifiers;
    }

    [specifiers addObject:[self aq_groupWithIdentifier:@"AQLicensesNoticesGroup"
                                                  name:nil
                                                footer:AQLocalizedString(@"AirQuick is licensed under AGPL-3.0-only. Third-party components retain their own licenses.")]];
    NSMutableArray *texts = [NSMutableArray array];
    for (AQLicenseFile *file in files) {
        if (file.isNotices) {
            [specifiers addObject:[self aq_linkForFile:file title:AQLocalizedString(@"Third-party notices")]];
        } else {
            [texts addObject:[self aq_linkForFile:file title:file.title]];
        }
    }
    if (texts.count > 0) {
        [specifiers addObject:[self aq_groupWithIdentifier:@"AQLicensesTextsGroup"
                                                      name:AQLocalizedString(@"License texts")
                                                    footer:nil]];
        [specifiers addObjectsFromArray:texts];
    }
    return specifiers;
}

- (PSSpecifier *)aq_groupWithIdentifier:(NSString *)identifier name:(NSString *)name footer:(NSString *)footer {
    PSSpecifier *group = [PSSpecifier preferenceSpecifierNamed:name ?: @""
                                                        target:nil
                                                           set:NULL
                                                           get:NULL
                                                        detail:Nil
                                                          cell:PSGroupCell
                                                          edit:Nil];
    group.identifier = identifier;
    if (footer.length > 0) {
        [group setProperty:footer forKey:@"footerText"];
    }
    return group;
}

- (PSSpecifier *)aq_linkForFile:(AQLicenseFile *)file title:(NSString *)title {
    PSSpecifier *link = [PSSpecifier preferenceSpecifierNamed:title
                                                       target:self
                                                          set:NULL
                                                          get:NULL
                                                       detail:AQLicenseTextController.class
                                                         cell:PSLinkCell
                                                         edit:Nil];
    link.identifier = file.fileName;
    [link setProperty:file.path forKey:AQLicensePathKey];
    [link setProperty:title forKey:AQLicenseTitleKey];
    return link;
}

@end
