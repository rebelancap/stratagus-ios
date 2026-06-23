//
//  DataImportViewController.m
//  Stratagus (iOS)
//

#import "DataImportViewController.h"
#import "StratagusDataHelper.h"
#import "WartoolBridge.h"
#import "InnoextractBridge.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface DataImportViewController () <UIDocumentPickerDelegate>
@property (nonatomic, strong) UIButton *importButton;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *bodyLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation DataImportViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.10 alpha:1.0];

    self.titleLabel = [self labelWithSize:26 weight:UIFontWeightBold];
    self.titleLabel.text = @"Warcraft II Data Required";

    self.bodyLabel = [self labelWithSize:16 weight:UIFontWeightRegular];
    self.bodyLabel.text =
        @"To play, Stratagus needs the original Warcraft II data.\n\n"
        @"1. Put your Warcraft II files where the Files app can see them "
        @"(iCloud Drive, On My iPhone, or a USB drive).\n"
        @"2. Tap Import and pick a folder containing EITHER your GOG installer "
        @"(the \u201Csetup_*.exe\u201D plus its \u201C.bin\u201D), OR an "
        @"already-extracted \u201CInstall.mpq\u201D + \u201CSupport\u201D folder.\n\n"
        @"Everything runs on your device. A GOG installer takes several minutes "
        @"to unpack. (Intro videos are skipped; music is kept as WAV.)";

    self.importButton = [UIButton buttonWithType:UIButtonTypeSystem];
    [self.importButton setTitle:@"Import Game Data\u2026" forState:UIControlStateNormal];
    self.importButton.titleLabel.font = [UIFont systemFontOfSize:19 weight:UIFontWeightSemibold];
    [self.importButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.importButton.backgroundColor = [UIColor colorWithRed:0.20 green:0.45 blue:0.85 alpha:1.0];
    self.importButton.layer.cornerRadius = 12.0;
    self.importButton.contentEdgeInsets = UIEdgeInsetsMake(14, 28, 14, 28);
    [self.importButton addTarget:self
                          action:@selector(importTapped)
                forControlEvents:UIControlEventTouchUpInside];

    self.spinner = [[UIActivityIndicatorView alloc]
        initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleLarge];
    self.spinner.color = [UIColor whiteColor];
    self.spinner.hidesWhenStopped = YES;

    self.statusLabel = [self labelWithSize:15 weight:UIFontWeightMedium];
    self.statusLabel.text = @"";

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.titleLabel, self.bodyLabel, self.importButton, self.spinner, self.statusLabel
    ]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 22.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];

    UILayoutGuide *g = self.view.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerYAnchor constraintEqualToAnchor:self.view.centerYAnchor],
        [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:20],
        [stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-20],
    ]];
}

- (UILabel *)labelWithSize:(CGFloat)size weight:(UIFontWeight)weight {
    UILabel *l = [[UILabel alloc] init];
    l.numberOfLines = 0;
    l.textAlignment = NSTextAlignmentCenter;
    l.textColor = [UIColor colorWithWhite:0.92 alpha:1.0];
    l.font = [UIFont systemFontOfSize:size weight:weight];
    return l;
}

- (void)importTapped {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc]
            initForOpeningContentTypes:@[ UTTypeFolder ]];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

#pragma mark - UIDocumentPickerDelegate

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *folder = urls.firstObject;
    if (folder == nil) { return; }
    [self beginExtractionFromFolder:folder];
}

#pragma mark - Extraction

- (void)beginExtractionFromFolder:(NSURL *)folder {
    [self setBusy:YES status:@"Preparing\u2026"];

    BOOL scoped = [folder startAccessingSecurityScopedResource];
    NSString *src = folder.path;
    NSString *dst = [StratagusDataHelper dataWargusDirectory];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *err = nil;
        BOOL ok = YES;
        NSString *wartoolSrc = src;

        // If the folder holds a GOG installer (setup_*.exe + setup_*.bin), unpack it
        // with innoextract first, into a temp dir that then feeds the wartool step.
        NSString *exe = nil, *bin = nil;
        if ([InnoextractBridge findInstallerInFolder:src exePath:&exe binPath:&bin]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self setBusy:YES status:@"Unpacking the GOG installer\u2026\nThis can take several minutes."];
            });
            wartoolSrc = [[StratagusDataHelper documentsDirectory]
                          stringByAppendingPathComponent:@"_wc2_extract"];
            [[NSFileManager defaultManager] removeItemAtPath:wartoolSrc error:nil];
            ok = [InnoextractBridge extractInstallerExe:exe bin:bin toDir:wartoolSrc errorMessage:&err];
        }

        if (ok) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self setBusy:YES status:@"Extracting game data\u2026\nThis can take a few minutes."];
            });
            ok = [WartoolBridge extractFromSourceDir:wartoolSrc toDataDir:dst errorMessage:&err];
        }

        // Reclaim the ~500 MB innoextract intermediate (Install.mpq etc.) once wartool is done.
        if (![wartoolSrc isEqualToString:src]) {
            [[NSFileManager defaultManager] removeItemAtPath:wartoolSrc error:nil];
        }

        if (scoped) { [folder stopAccessingSecurityScopedResource]; }

        dispatch_async(dispatch_get_main_queue(), ^{
            if (ok) {
                [self setBusy:NO status:@"Done!"];
                if (self.onImportComplete) { self.onImportComplete(); }
            } else {
                [self setBusy:NO status:@""];
                [self showError:(err ?: @"Extraction failed.")];
            }
        });
    });
}

- (void)setBusy:(BOOL)busy status:(NSString *)status {
    self.importButton.hidden = busy;
    self.importButton.enabled = !busy;
    self.bodyLabel.hidden = busy;
    self.statusLabel.text = status ?: @"";
    if (busy) { [self.spinner startAnimating]; } else { [self.spinner stopAnimating]; }
}

- (void)showError:(NSString *)message {
    UIAlertController *a =
        [UIAlertController alertControllerWithTitle:@"Import Failed"
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK"
                                          style:UIAlertActionStyleDefault
                                        handler:^(UIAlertAction *x) {
        [self setBusy:NO status:@""];
    }]];
    [self presentViewController:a animated:YES completion:nil];
}

- (BOOL)prefersStatusBarHidden { return YES; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}

@end
