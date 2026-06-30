//
//  SceneDelegate.m
//  Stratagus (iOS)
//
//  Two jobs:
//
//  1. willConnectToSession creates GameViewController programmatically (no
//     storyboard), which kicks off the launch chain:
//       GameViewController.viewDidAppear -> startStratagus -> stratagusMain()
//     Inside stratagusMain, the engine eventually calls SDL_CreateWindow, which
//     under the iOS 27 SDK produces a UIWindow with no windowScene. iOS hides
//     such windows -> black screen.
//
//  2. iOS_GraftSDLWindow() is a C-linkage bridge the engine calls right after
//     SDL_CreateWindow (engine/src/video/sdl.cpp, [stratagus-ios patch]). It
//     attaches our active UIWindowScene to SDL's window and makes it key+visible,
//     lifting the iOS 27 visibility suppression.
//
//  Lifecycle events are routed to SDL via the scene* callbacks since UIKit no
//  longer delivers application* callbacks under scene-based apps.
//

#import "SceneDelegate.h"
#import "GameViewController.h"
#import <SDL2/SDL.h>
#import <SDL2/SDL_syswm.h>

// [stratagus-ios patch] Find the app-wide first responder. sendAction:to:nil
// routes the selector to whoever currently holds first responder; the handler
// stashes it here. Used by the dismiss path below to finalize (unmark) and
// resign the active text session directly.
static __weak UIResponder *gSTKFoundResponder = nil;
@interface UIResponder (STKFindFirstResponder)
- (void)stk_captureFirstResponder:(id)sender;
@end
@implementation UIResponder (STKFindFirstResponder)
- (void)stk_captureFirstResponder:(id)sender { gSTKFoundResponder = self; }
@end
static UIResponder *STK_CurrentFirstResponder(void) {
    gSTKFoundResponder = nil;
    [[UIApplication sharedApplication] sendAction:@selector(stk_captureFirstResponder:)
                                              to:nil from:nil forEvent:nil];
    return gSTKFoundResponder;
}

// [stratagus-ios patch] The SDL UIWindow we graft the scene onto (set in
// iOS_GraftSDLWindow). Weak so we never retain SDL's window. Used to re-assert
// the SDL view's frame on resume.
static __weak UIWindow *STKGraftedSDLWindow = nil;

// [stratagus-ios patch] The engine runs its own blocking main
// loop and pumps the iOS run loop only in ~0us-timeout bursts (SDL's
// UIKit_PumpEvents), which service run-loop SOURCES but never let run-loop TIMERS
// fire. iOS's keyboard is out-of-process (RemoteTextInput over XPC) and finalizes
// AND tears down its session through timer-driven, async steps. Starved of timer
// time, a session is left half-established/half-torn-down -- so the next keyboard
// comes up on a stale sessionID ('requires a valid sessionID', logged right at
// show) and eventually orphans on screen with a dead Done button. Running the
// REAL run loop for a short fixed window at show/hide lets those timers fire and
// the session settle, exactly as a normal UIKit app's continuous loop would.
// This is the fix for the keyboard sticking. Must be called on the main thread.
static void STK_PumpRunLoop(CFTimeInterval seconds) {
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, seconds, false);
}

// [stratagus-ios patch] On resume from background/lock the SDL view sometimes
// comes back mis-framed -- shoved down so the game sits low with black above,
// and stuck there (the same visual failure the keyboard bug produced). Force the
// SDL root view back to fill its window; the engine then receives a normal
// RESIZED and redraws full-screen. A no-op when the frame is already correct.
static void STK_ResetSDLViewFrame(void) {
    UIWindow *win = STKGraftedSDLWindow;
    if (!win) { return; }
    UIViewController *vc = win.rootViewController;
    if (!vc) { return; }
    CGRect target = win.bounds;
    if (!CGRectEqualToRect(vc.view.frame, target)) {
        vc.view.frame = target;
    }
}

// [stratagus-ios patch] Force the on-screen keyboard down. Once the user has
// typed a character a RemoteTextInput session is active and SDL's
// resignFirstResponder on its hidden text field doesn't reliably dismiss the
// keyboard, so we:
//   1. commit any in-progress (marked / auto-correcting) text -- it's that live
//      session, not the responder itself, that keeps the keyboard up;
//   2. route resignFirstResponder to whatever holds first-responder app-wide
//      (works even if the responder isn't in the window we expect); and
//   3. force-end editing on our grafted window as a backstop.
// With the per-frame run-loop window (STK_PumpRunLoop, applied around keyboard
// activity in sdl.cpp) the session tears down cleanly, so no post-dismiss
// recovery is needed. The engine calls this from its keyboard-dismiss path
// (sdl.cpp) on the main thread; guard the thread anyway.
void iOS_ForceDismissKeyboard(void) {
    void (^work)(void) = ^{
        UIApplication *app = [UIApplication sharedApplication];
        UIResponder *fr = STK_CurrentFirstResponder();
        // Commit any in-progress (marked / auto-correcting) text before resigning.
        if ([fr conformsToProtocol:@protocol(UITextInput)]) {
            id<UITextInput> ti = (id<UITextInput>)fr;
            if ([ti respondsToSelector:@selector(unmarkText)]) { [ti unmarkText]; }
        }
        if (fr) { [fr resignFirstResponder]; }
        [app sendAction:@selector(resignFirstResponder) to:nil from:nil forEvent:nil];
        UIWindow *win = STKGraftedSDLWindow;
        if (win) { [win endEditing:YES]; }
    };
    if ([NSThread isMainThread]) { work(); }
    else { dispatch_async(dispatch_get_main_queue(), work); }
}

// [stratagus-ios patch] Pre-warm the keyboard subsystem once, shortly after
// launch. The very first becomeFirstResponder cold-starts iOS's keyboard /
// RemoteTextInput process, which blocks the main thread ~1.8s (measured) -- that's
// the music cut-out the first time a save dialog opens. Doing it here, behind the
// title/loading screen, pays that cost up front so the first in-game keyboard is
// fast. A throwaway field made first responder and resigned within the same
// run-loop turn warms the subsystem without ever presenting the keyboard (no
// visible flash); the synchronous cold-start happens inside becomeFirstResponder.
static void STK_PrewarmKeyboard(void) {
    UIWindow *win = STKGraftedSDLWindow;
    if (!win) { return; }
    UITextField *primer = [[UITextField alloc] initWithFrame:CGRectZero];
    // Match SDL's hidden text field's traits (SDL_uikitviewcontroller.m
    // [stratagus-ios patch]) so we warm exactly the asset sets it will use.
    primer.autocorrectionType = UITextAutocorrectionTypeNo;
    primer.spellCheckingType = UITextSpellCheckingTypeNo;
    primer.smartQuotesType = UITextSmartQuotesTypeNo;
    primer.smartDashesType = UITextSmartDashesTypeNo;
    primer.smartInsertDeleteType = UITextSmartInsertDeleteTypeNo;
    if (@available(iOS 17.0, *)) { primer.inlinePredictionType = UITextInlinePredictionTypeNo; }
    [win addSubview:primer];
    [primer becomeFirstResponder];
    STK_PumpRunLoop(0.30);          // let the warm-up session fully establish
    // Trigger the first-edit path. iOS cold-loads a text-input asset set via
    // UnifiedAssetFramework on the first insert+delete -- a ~1.8s main-thread
    // stall, once per device (cached to disk across launches). Doing it here,
    // behind the loading screen, makes a fresh install's first in-game backspace
    // instant.
    [primer insertText:@"a"];
    [primer deleteBackward];
    STK_PumpRunLoop(0.50);          // let that asset load finish
    [primer resignFirstResponder];
    STK_PumpRunLoop(0.30);          // ...and fully tear down, so field 1 is clean
    [primer removeFromSuperview];
}

@implementation SceneDelegate

- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)session
                 options:(UISceneConnectionOptions *)connectionOptions {
    UIWindowScene *windowScene = (UIWindowScene *)scene;

    GameViewController *gameVC = [[GameViewController alloc] init];
    self.window = [[UIWindow alloc] initWithWindowScene:windowScene];
    self.window.rootViewController = gameVC;
    [self.window makeKeyAndVisible];

    NSLog(@"[SCENE] launched: rootVC=%@", NSStringFromClass([gameVC class]));
}

// ---- SDL lifecycle routing (UIKit doesn't call AppDelegate.* under scenes) ----

- (void)sceneWillResignActive:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_WILLENTERBACKGROUND; SDL_PushEvent(&e);
}
- (void)sceneDidEnterBackground:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_DIDENTERBACKGROUND; SDL_PushEvent(&e);
}
- (void)sceneWillEnterForeground:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_WILLENTERFOREGROUND; SDL_PushEvent(&e);
}
- (void)sceneDidBecomeActive:(UIScene *)scene {
    SDL_Event e; e.type = SDL_APP_DIDENTERFOREGROUND; SDL_PushEvent(&e);
    // [stratagus-ios patch] Recover from the resume mis-frame: re-assert the SDL
    // view's frame just after SDL's own foreground layout has run.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ STK_ResetSDLViewFrame(); });
}

@end

// ============================================================================
// C-linkage bridge for the engine.
//
// engine/src/video/sdl.cpp ([stratagus-ios patch]) calls this right after
// SDL_CreateWindow succeeds. We assign our active UIWindowScene to SDL's
// freshly created UIWindow and re-assert visibility, satisfying the iOS 27
// requirement that a UIWindow have a windowScene to be displayed.
// ============================================================================

void iOS_GraftSDLWindow(void *sdlWindowPtr) {
    if (!sdlWindowPtr) return;

    // The engine passes the SDL_Window* (TheWindow), NOT a UIWindow. Extract the
    // real UIKit window that SDL created via SDL_GetWindowWMInfo. (Casting the
    // SDL_Window struct straight to UIWindow and messaging it is a SIGSEGV.)
    SDL_Window *sdlWin = (SDL_Window *)sdlWindowPtr;
    SDL_SysWMinfo wmInfo;
    SDL_VERSION(&wmInfo.version);
    if (!SDL_GetWindowWMInfo(sdlWin, &wmInfo)) {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: SDL_GetWindowWMInfo failed: %s", SDL_GetError());
        return;
    }
    if (wmInfo.subsystem != SDL_SYSWM_UIKIT) {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: not a UIKit window (subsystem=%d)", wmInfo.subsystem);
        return;
    }
    UIWindow *sdlWindow = wmInfo.info.uikit.window;
    if (!sdlWindow) {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: uikit.window is nil");
        return;
    }

    UIWindowScene *windowScene = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if ([s isKindOfClass:[UIWindowScene class]] &&
            s.activationState == UISceneActivationStateForegroundActive) {
            windowScene = (UIWindowScene *)s;
            break;
        }
    }
    if (!windowScene) {
        for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
            if ([s isKindOfClass:[UIWindowScene class]]) {
                windowScene = (UIWindowScene *)s;
                break;
            }
        }
    }

    if (windowScene) {
        sdlWindow.windowScene = windowScene;
        [sdlWindow makeKeyAndVisible];
        STKGraftedSDLWindow = sdlWindow; // [stratagus-ios patch] for resume reset
        // [stratagus-ios patch] Keyboard mis-frame fix. When the soft keyboard
        // finishes showing/hiding, iOS (on iOS 27) leaves the SDL view shoved
        // down -- the game ends up low on screen with black above, and stuck.
        // SDL's own updateKeyboard resets the frame during keyboardWILLShow,
        // i.e. BEFORE iOS runs its keyboard layout pass, so the reset gets
        // overwritten. We re-assert the full-screen frame on DID-show/hide,
        // once that layout has settled (same approach that fixes the resume
        // mis-frame above). The keyboard then just floats over the bottom while
        // the game stays full-screen.
        static dispatch_once_t kbObsOnce;
        dispatch_once(&kbObsOnce, ^{
            NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
            void (^reassert)(void) = ^{
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ STK_ResetSDLViewFrame(); });
            };
            [nc addObserverForName:UIKeyboardDidShowNotification object:nil queue:nil
                        usingBlock:^(NSNotification *n){ reassert(); }];
            [nc addObserverForName:UIKeyboardDidHideNotification object:nil queue:nil
                        usingBlock:^(NSNotification *n){ reassert(); }];
        });
        // [stratagus-ios patch] Warm the keyboard subsystem once, ~0.5s after the
        // window is up (behind the title/loading screen), so the first in-game
        // save dialog doesn't pay the ~1.8s keyboard cold-start.
        static dispatch_once_t kbPrewarmOnce;
        dispatch_once(&kbPrewarmOnce, ^{
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ STK_PrewarmKeyboard(); });
        });
        NSLog(@"[SCENE] grafted SDL window to scene: %@", sdlWindow);
    } else {
        NSLog(@"[SCENE] iOS_GraftSDLWindow: no UIWindowScene available");
    }
}

// ============================================================================
// [stratagus-ios patch] M6 touch polish: on-screen control-group / hotkey bar,
// haptic feedback, and the SDL-event injection that drives them.
//
// The engine (engine/src/video/sdl.cpp) calls:
//   * iOS_SetupTouchOverlay(TheWindow) once the SDL window exists,
//   * iOS_SetOverlayVisible(eligible, mapCenterFrac) as a game starts / stops
//     (also centres the bar over the map viewport, right of the UI panel),
//   * iOS_ToggleOverlay() from a three-finger tap to show / hide the bar,
//   * iOS_Haptic(kind) from the touch gesture handlers.
//
// The bar injects events straight into SDL's queue; the engine's normal input
// path (WaitEventsOneFrame -> SdlDoEvent) consumes them on the same (main)
// thread, so no synchronization is needed:
//   * select group N -> SDL_TEXTINPUT "N"          (a bare digit is text input;
//                       the engine maps it to UiSelectGroup)
//   * assign group N -> Ctrl down, digit, Ctrl up  (engine -> UiDefineGroup)
// Touches that miss a button fall through to SDL's game view (see the
// passthrough hit-test), so the bar never steals map taps.
// ============================================================================

#pragma mark - M6 touch overlay

// --- SDL event injection (engine input path) ---

// Engine one-shot actions (engine/src/video/sdl.cpp): 1 idle worker, 2 centre on
// base, 3 select army. Stashed by the engine and run at the next frame top.
extern void Stratagus_TouchAction(int action);

static void STK_InjectKey(SDL_Keycode key, BOOL down)
{
    SDL_Event e; SDL_zero(e);
    e.type = down ? SDL_KEYDOWN : SDL_KEYUP;
    e.key.state = down ? SDL_PRESSED : SDL_RELEASED;
    e.key.keysym.sym = key;
    e.key.keysym.scancode = SDL_GetScancodeFromKey(key);
    SDL_PushEvent(&e);
}

// Bare digit -> select control group (the engine treats it as text input).
static void STK_SelectGroup(int n)
{
    SDL_Event e; SDL_zero(e);
    e.type = SDL_TEXTINPUT;
    e.text.text[0] = (char)('0' + n);
    e.text.text[1] = '\0';
    SDL_PushEvent(&e);
}

// Ctrl + digit -> assign the current selection to a control group.
static void STK_AssignGroup(int n)
{
    STK_InjectKey(SDLK_LCTRL, YES);
    SDL_Keycode dk = (SDL_Keycode)(SDLK_0 + n);
    STK_InjectKey(dk, YES);
    STK_InjectKey(dk, NO);
    STK_InjectKey(SDLK_LCTRL, NO);
}

// --- passthrough container: only the buttons take touches; everything else in
//     the bar's frame falls through to SDL's game view below. ---
static void STK_Relayout(void); // re-centre the bar over the map (defined below)
@interface STKPassthroughView : UIView
@end
@implementation STKPassthroughView
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return [hit isKindOfClass:[UIControl class]] ? hit : nil;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    STK_Relayout(); // keep the bar centred over the map on rotate / size change
}
@end

// --- the overlay controller (singleton) ---
@interface STKTouchOverlay : NSObject
@property (nonatomic, weak)   UIWindow *hostWindow;
@property (nonatomic, strong) STKPassthroughView *container;
@property (nonatomic, strong) UIButton *assignButton;
@property (nonatomic, assign) BOOL assignMode;
@property (nonatomic, assign) BOOL gameEligible;     // engine: a human game is running
@property (nonatomic, assign) BOOL userWantsGroups;  // three-finger toggles the SET/1-5 cluster (default YES)
@property (nonatomic, assign) CGFloat mapCenterFrac; // map viewport centre [0,1]
@property (nonatomic, strong) NSLayoutConstraint *centerXConstraint;
@property (nonatomic, strong) UIStackView *groupStack; // SET + 1..5 (toggle target)
@property (nonatomic, strong) UIImpactFeedbackGenerator *lightGen;
@property (nonatomic, strong) UIImpactFeedbackGenerator *mediumGen;
@property (nonatomic, strong) UIImpactFeedbackGenerator *rigidGen;
@property (nonatomic, strong) UINotificationFeedbackGenerator *notifGen;
+ (instancetype)shared;
- (void)setupOnWindow:(UIWindow *)win;
- (void)setGameEligible:(BOOL)eligible mapCenterFrac:(CGFloat)frac;
- (void)toggleUserGroups;
- (void)relayout;
- (void)haptic:(int)kind;
@end

@implementation STKTouchOverlay

+ (instancetype)shared {
    static STKTouchOverlay *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [STKTouchOverlay new]; });
    return s;
}

- (instancetype)init {
    if ((self = [super init])) {
        _userWantsGroups = NO;   // group cluster hidden by default; three-finger shows it
        _mapCenterFrac = 0.5;
    }
    return self;
}

- (void)prepareHaptics {
    if (self.lightGen) return;
    self.lightGen  = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    self.mediumGen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium];
    self.rigidGen  = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleRigid];
    self.notifGen  = [[UINotificationFeedbackGenerator alloc] init];
    [self.lightGen prepare]; [self.mediumGen prepare];
    [self.rigidGen prepare]; [self.notifGen prepare];
}

- (void)haptic:(int)kind {
    [self prepareHaptics];
    switch (kind) {
        case 0: [self.lightGen impactOccurred];  [self.lightGen prepare];  break;
        case 1: [self.mediumGen impactOccurred]; [self.mediumGen prepare]; break;
        case 2: [self.rigidGen impactOccurred];  [self.rigidGen prepare];  break;
        case 3: [self.notifGen notificationOccurred:UINotificationFeedbackTypeSuccess]; [self.notifGen prepare]; break;
        case 4: [self.notifGen notificationOccurred:UINotificationFeedbackTypeError];   [self.notifGen prepare]; break;
        default: break;
    }
}

- (UIButton *)makeButton:(NSString *)title tag:(NSInteger)tag diameter:(CGFloat)d fontSize:(CGFloat)fs action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.tag = tag;
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:fs weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = 0.6;
    b.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    b.layer.cornerRadius = d / 2.0;   // full circle
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.30].CGColor;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    [b.widthAnchor  constraintEqualToConstant:d].active = YES;
    [b.heightAnchor constraintEqualToConstant:d].active = YES;
    return b;
}

- (void)setupOnWindow:(UIWindow *)win {
    if (!win) return;
    if (self.container && self.hostWindow == win) return;       // already built
    if (self.container) { [self.container removeFromSuperview]; self.container = nil; }
    self.hostWindow = win;
    [self prepareHaptics];

    STKPassthroughView *c = [[STKPassthroughView alloc] initWithFrame:win.bounds];
    c.backgroundColor = UIColor.clearColor;
    c.translatesAutoresizingMaskIntoConstraints = NO;
    [win addSubview:c];
    [NSLayoutConstraint activateConstraints:@[
        [c.leadingAnchor  constraintEqualToAnchor:win.leadingAnchor],
        [c.trailingAnchor constraintEqualToAnchor:win.trailingAnchor],
        [c.topAnchor      constraintEqualToAnchor:win.topAnchor],
        [c.bottomAnchor   constraintEqualToAnchor:win.bottomAnchor],
    ]];
    self.container = c;

    // Horizontal row: [SET][1..9], pinned bottom-trailing inside the safe area.
    UIStackView *row = [[UIStackView alloc] init];
    row.axis = UILayoutConstraintAxisHorizontal;
    row.spacing = 6.0;
    row.alignment = UIStackViewAlignmentCenter;
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [c addSubview:row];

    const CGFloat kDia = 46.0;
    // Action buttons (AoE-style icons) -- always visible during a game:
    // idle worker, centre on base, select army.
    [row addArrangedSubview:[self makeButton:@"\U0001F4A4" tag:0 diameter:kDia fontSize:22.0 action:@selector(idleTapped:)]];   // sleep
    [row addArrangedSubview:[self makeButton:@"\U0001F3F0" tag:0 diameter:kDia fontSize:22.0 action:@selector(baseTapped:)]];   // castle
    UIButton *armyBtn = [self makeButton:@"\u2694\uFE0F" tag:0 diameter:kDia fontSize:22.0 action:@selector(armyTapped:)];      // swords
    [row addArrangedSubview:armyBtn];

    // Control-group cluster: SET + 1..5, nested in its own stack so a three-finger
    // tap can collapse just this part while the action buttons above stay put.
    UIStackView *groups = [[UIStackView alloc] init];
    groups.axis = UILayoutConstraintAxisHorizontal;
    groups.spacing = 6.0;
    groups.alignment = UIStackViewAlignmentCenter;
    self.assignButton = [self makeButton:@"SET" tag:0 diameter:kDia fontSize:15.0 action:@selector(assignTapped:)];
    [groups addArrangedSubview:self.assignButton];
    for (int n = 1; n <= 5; n++) {
        UIButton *b = [self makeButton:[NSString stringWithFormat:@"%d", n]
                                   tag:n diameter:kDia fontSize:18.0 action:@selector(groupTapped:)];
        [groups addArrangedSubview:b];
    }
    self.groupStack = groups;
    [row addArrangedSubview:groups];
    [row setCustomSpacing:14.0 afterView:armyBtn]; // gap before the group cluster

    UILayoutGuide *safe = c.safeAreaLayoutGuide;
    // Centre the bar over the map viewport (centre fraction comes from the
    // engine). Keep it on-screen with required edge limits; the centring
    // constraint yields to those if centring would push the bar past an edge
    // (e.g. a 4:3 resolution where the map centre sits far to the right).
    self.centerXConstraint = [row.centerXAnchor constraintEqualToAnchor:c.centerXAnchor constant:0.0];
    self.centerXConstraint.priority = UILayoutPriorityDefaultHigh; // yields to the edge limits
    [NSLayoutConstraint activateConstraints:@[
        self.centerXConstraint,
        [row.leadingAnchor  constraintGreaterThanOrEqualToAnchor:safe.leadingAnchor  constant:8.0],
        [row.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-8.0],
        [row.bottomAnchor   constraintEqualToAnchor:safe.bottomAnchor constant:-6.0],
    ]];

    c.alpha = 0.0;                    // hidden until eligible + the user wants it
    c.userInteractionEnabled = NO;
    [self applyCenter];
    NSLog(@"[SCENE] M6 touch overlay built");
}

- (void)updateAssignButton {
    if (self.assignMode) {
        self.assignButton.backgroundColor = [UIColor colorWithRed:0.90 green:0.66 blue:0.10 alpha:0.90];
        [self.assignButton setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
    } else {
        self.assignButton.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
        [self.assignButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    }
}

- (void)assignTapped:(UIButton *)b {
    self.assignMode = !self.assignMode;
    [self updateAssignButton];
    [self haptic:1];
}

- (void)groupTapped:(UIButton *)b {
    int n = (int)b.tag;
    if (self.assignMode) {
        STK_AssignGroup(n);
        self.assignMode = NO;
        [self updateAssignButton];
        [self haptic:3];           // success
    } else {
        STK_SelectGroup(n);
        [self haptic:0];           // light
    }
}

- (void)idleTapped:(UIButton *)b { Stratagus_TouchAction(1); [self haptic:0]; } // next idle worker
- (void)baseTapped:(UIButton *)b { Stratagus_TouchAction(2); [self haptic:0]; } // centre on base
- (void)armyTapped:(UIButton *)b { Stratagus_TouchAction(3); [self haptic:1]; } // select army

- (void)applyCenter {
    if (!self.container || !self.centerXConstraint) return;
    CGFloat w = self.container.bounds.size.width;
    if (w <= 0.0) w = self.hostWindow.bounds.size.width;
    CGFloat want = (self.mapCenterFrac - 0.5) * w;
    if (fabs(want - self.centerXConstraint.constant) > 0.5) {
        self.centerXConstraint.constant = want;   // guarded so layoutSubviews can't loop
    }
}

- (void)relayout {
    [self applyCenter];
}

- (void)applyVisibility {
    if (!self.container) return;
    BOOL eligible = self.gameEligible;                 // in a game, not in a menu
    self.container.userInteractionEnabled = eligible;
    if (!eligible) { self.assignMode = NO; [self updateAssignButton]; }
    BOOL hideGroups = !self.userWantsGroups;
    [UIView animateWithDuration:0.18 animations:^{
        self.container.alpha = eligible ? 1.0 : 0.0;
        // Only assign when it actually changes: UIStackView keeps an internal
        // hidden counter, and redundant identical sets (one per startup
        // eligibility/centre update) make the first real toggle a no-op.
        if (self.groupStack.hidden != hideGroups) {
            self.groupStack.hidden = hideGroups;       // action buttons stay visible
        }
    }];
}

- (void)setGameEligible:(BOOL)eligible mapCenterFrac:(CGFloat)frac {
    self.gameEligible = eligible;
    if (frac > 0.05 && frac < 0.95) { self.mapCenterFrac = frac; }
    [self applyCenter];
    [self applyVisibility];
}

- (void)toggleUserGroups {
    self.userWantsGroups = !self.userWantsGroups;
    [self applyVisibility];
}

@end

// --- C bridges called by the engine (plain C linkage in this .m file) ---

static UIWindow *STK_UIWindowFromSDL(void *sdlWindowPtr) {
    if (!sdlWindowPtr) return nil;
    SDL_Window *w = (SDL_Window *)sdlWindowPtr;
    SDL_SysWMinfo info; SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(w, &info)) return nil;
    if (info.subsystem != SDL_SYSWM_UIKIT) return nil;
    return info.info.uikit.window;
}

void iOS_SetupTouchOverlay(void *sdlWindowPtr) {
    UIWindow *win = STK_UIWindowFromSDL(sdlWindowPtr);
    if (win) { [[STKTouchOverlay shared] setupOnWindow:win]; }
}

void iOS_SetOverlayVisible(int visible, float mapCenterFrac) {
    [[STKTouchOverlay shared] setGameEligible:(visible != 0) mapCenterFrac:(CGFloat)mapCenterFrac];
}

void iOS_ToggleOverlay(void) {
    [[STKTouchOverlay shared] toggleUserGroups];
}

void iOS_Haptic(int kind) {
    [[STKTouchOverlay shared] haptic:kind];
}

static void STK_Relayout(void) {
    [[STKTouchOverlay shared] relayout];
}
