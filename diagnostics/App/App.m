#import <UIKit/UIKit.h>
#import <notify.h>
#import "../Report.h"

@interface AQDiagnosticsController : UIViewController
@property(nonatomic, strong) UITextView *statusView;
@property(nonatomic, strong) UIButton *startButton;
@property(nonatomic, strong) UIButton *shareButton;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSURL *sharedFile;
@property(nonatomic) BOOL waiting;
@property(nonatomic) BOOL starting;
@property(nonatomic) BOOL exporting;
@property(nonatomic) NSTimeInterval deadline;
@property(nonatomic, copy) NSString *previousSession;
@end

@implementation AQDiagnosticsController
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    return button;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"AirQuick 診断";
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    UILabel *help = [UILabel new]; help.numberOfLines = 0;
    help.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    help.text = @"1. 診断を開始\n2. このアプリを離れ、純正AirDropで不具合を再現\n3. 戻って「停止して共有」\n\nPC・SSHは不要です。最大10分・8 MiB。AirQuick本体の設定や送受信処理は変更しません。";
    self.statusView = [UITextView new];
    self.statusView.editable = NO;
    self.statusView.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightRegular];
    self.statusView.accessibilityLabel = @"診断の状態";
    self.startButton = [self button:@"診断を開始" action:@selector(start)];
    self.shareButton = [self button:@"停止して共有" action:@selector(stopAndShare)];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[help, self.startButton, self.shareButton, self.statusView]];
    stack.axis = UILayoutConstraintAxisVertical; stack.spacing = 12;
    stack.translatesAutoresizingMaskIntoConstraints = NO; [self.view addSubview:stack];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20], [stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20], [stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16], [stack.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-12]]];
    self.timer = [NSTimer scheduledTimerWithTimeInterval:1 target:self selector:@selector(refresh) userInfo:nil repeats:YES];
    [self refresh];
}
- (void)showError:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"診断ログ" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)start {
    if (self.waiting || self.exporting) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"診断を開始" message:@"前回の端末内ログを上書きします。残す場合は先に共有してください。開始後、純正AirDrop画面で送受信を再現してください。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"キャンセル" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"記録を開始" style:UIAlertActionStyleDestructive handler:^(__unused UIAlertAction *action) {
        self.previousSession = AQReadDiagnosticStatus()[@"session"];
        self.starting = YES; self.waiting = YES;
        self.deadline = NSProcessInfo.processInfo.systemUptime + 10;
        notify_post("com.yyyywaiwai.airquick.diagnostics.start");
        [self refresh];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)stopAndShare {
    if (self.waiting || self.exporting) return;
    self.starting = NO; self.waiting = YES;
    self.deadline = NSProcessInfo.processInfo.systemUptime + 10;
    notify_post("com.yyyywaiwai.airquick.diagnostics.stop");
    [self refresh];
}
- (void)refresh {
    NSDictionary *status = AQReadDiagnosticStatus();
    NSString *state = status[@"state"], *reason = status[@"reason"];
    NSString *label = @{@"idle": @"待機中", @"running": @"記録中", @"stopped": @"停止済み", @"error": @"取得エラー"}[state ?: @""] ?: @"診断サービスに接続していません";
    self.statusView.text = [NSString stringWithFormat:@"%@\n理由: %@\n保存イベント: %@\n診断: %@ / BLE: %@\nBluetooth: %@ / AirQuick: %@\nサイズ: %@ bytes\n\n%@", label, reason ?: @"status_unavailable", status[@"eventsSaved"] ?: @0, status[@"diagnostic"] ?: @0, status[@"ble"] ?: @0, status[@"bluetooth"] ?: @0, status[@"airquick"] ?: @0, status[@"bytes"] ?: @0,
        [status[@"diagnostic"] unsignedIntegerValue] ? @"取得件数は動作成功を意味しません。再現操作の後に共有してください。" : @"診断イベントがまだありません。純正AirDrop画面を開いて15秒以上待ってください。サービス未接続の場合はパッケージを再導入してください。"];
    if (self.waiting) {
        if (NSProcessInfo.processInfo.systemUptime >= self.deadline) {
            self.waiting = NO;
            [self showError:@"サービスの応答を確認できませんでした。パッケージの導入状態を確認してください。未完了の原本は共有していません。"];
        } else if (self.starting) {
            if (status && ![status[@"session"] isEqual:self.previousSession] && ![state isEqual:@"idle"]) self.waiting = NO;
        } else if ([state isEqual:@"stopped"] || [state isEqual:@"error"]) {
            self.waiting = NO; [self exportReport];
        } else if ([state isEqual:@"idle"]) {
            self.waiting = NO; [self showError:@"先に「診断を開始」を押してください。"];
        }
    }
    self.startButton.enabled = !self.waiting && !self.exporting && ![state isEqual:@"running"];
    self.shareButton.enabled = !self.waiting && !self.exporting && ([state isEqual:@"running"] || [state isEqual:@"stopped"] || [state isEqual:@"error"]);
}
- (void)exportReport {
    self.exporting = YES;
    self.startButton.enabled = self.shareButton.enabled = NO;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *error = nil;
        NSURL *url = AQExportDiagnosticReport(&error);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!url) { self.exporting = NO; [self showError:@"共有用ログの作成に失敗しました。空き容量と診断サービスの状態を確認してください。ユーザーの他のファイルは変更していません。"]; return; }
            self.sharedFile = url;
            UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
            sheet.popoverPresentationController.sourceView = self.shareButton;
            sheet.popoverPresentationController.sourceRect = self.shareButton.bounds;
            sheet.completionWithItemsHandler = ^(__unused UIActivityType activity, __unused BOOL done, __unused NSArray *items, __unused NSError *shareError) {
                if (self.sharedFile) [NSFileManager.defaultManager removeItemAtURL:self.sharedFile error:nil];
                self.sharedFile = nil; self.exporting = NO; [self refresh];
            };
            [self presentViewController:sheet animated:YES completion:nil];
        });
    });
}
@end

@interface AQDiagnosticsApp : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation AQDiagnosticsApp
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    (void)app; (void)options;
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[UINavigationController alloc] initWithRootViewController:[AQDiagnosticsController new]];
    [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(AQDiagnosticsApp.class)); }
}
