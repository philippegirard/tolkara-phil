#import "TouchControls.h"
#import "TouchTrackpad.h"
#import "TouchCamera.h"
#import "TouchStick.h"
#import "AKSupport.h"
#import "TextInput.h"
#import <GameController/GameController.h>

NSString *const AKTouchControlsDefaultsKey = @"AKTouchControls";
NSString *const AKPointerAccelerationDefaultsKey = @"AKPointerAcceleration";
NSString *const AKPointerSpeedDefaultsKey = @"AKPointerSpeed";
BOOL AKPointerAccelerationEnabled(void) {
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:AKPointerAccelerationDefaultsKey];
    return ![saved isKindOfClass:NSNumber.class] || saved.boolValue;
}
double AKPointerSpeed(void) {
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:AKPointerSpeedDefaultsKey];
    double speed = [saved isKindOfClass:NSNumber.class] ? saved.doubleValue : 1;
    return isfinite(speed) && speed >= 0.1 && speed <= 10 ? speed : 1;
}
static NSString *const AKTouchTrackpadDefaultsKey = @"AKTouchTrackpadEnabled";
static NSString *const AKTouchStickDefaultsKey = @"AKTouchStickEnabled";
// Camera or cursor mode, remembered for games whose profile asks for camera
// mode (TOLKARA_TOUCH_MODE=camera); other games always use the trackpad.
static NSString *const AKTouchCursorModeDefaultsKey = @"AKTouchCursorMode";

// A column of `count` buttons on a grid of `rows`: 44 points on a 52-point
// pitch, shrunk (to 34 on 40) for the rows to fit between top and bottom. Rows
// that still do not fit run past the bottom, and the controls hide their
// buttons. The Duo's columns start at the top. Elsewhere the grid stands in
// the middle of the height and a column shorter than it stands at the grid's
// bottom (lowest), or, the outer of two columns, at its top.
static void AKTouchColumn(CGRect *frames, NSUInteger count, NSUInteger rows, CGFloat centre, CGFloat top, CGFloat bottom, BOOL middle, BOOL lowest) {
    CGFloat height = bottom - top;
    CGFloat pitch = MAX(40, MIN(52, floor((height + 6) / rows))), size = MIN(44, pitch - 6);
    CGFloat spare = height - (pitch * (rows - 1) + size);
    CGFloat x = floor(centre - size / 2), y = (middle && spare > 0 ? top + floor(spare / 2) : top) + (lowest ? (rows - count) * pitch : 0);
    for (NSUInteger i = 0; i < count; i++) frames[i] = CGRectMake(x, y + i * pitch, size, size);
}

AKTouchLayout AKTouchLayoutFor(CGSize size, UIEdgeInsets safe, CGRect strip) {
    AKTouchLayout layout;
    memset(&layout, 0, sizeof layout);
    layout.game = CGRectMake(0, 0, size.width, size.height);
    BOOL duo = !CGRectIsNull(strip);
    // The columns end 8 points above the home indicator's inset and start 8
    // from the top, or 20 on a screen with side insets, whose rounded corners
    // would cut a button nearer the top.
    CGFloat top = duo ? strip.origin.y : safe.top + (safe.left > 0 || safe.right > 0 ? 20 : 8), bottom = size.height - safe.bottom - 8;
    CGFloat width = duo ? strip.size.width : AKTouchControlsColumnWidth;
    NSUInteger columns = duo || bottom - top + 6 >= AKTouchLeftButtons * 50 ? 1 : 2, outer = columns == 2 ? AKTouchOuterButtons : 0;
    // What the game gives up at each edge. The Duo's strip is mirrored. Elsewhere
    // the inner column stands past the side inset, where the Dynamic Island
    // or a rounded corner may be, and an outer column in it or beside it.
    CGFloat left = duo ? width : width + MAX(safe.left, (columns - 1) * width);
    CGFloat right = duo ? width : width + MAX(safe.right, (columns - 1) * width);
    if (size.width - left - right < 400) return layout;
    layout.columns = columns;
    layout.bottom = bottom;
    layout.game = CGRectMake(left, 0, size.width - left - right, size.height);
    CGRect *buttons = layout.buttons;
    for (unsigned side = 0; side < 2; side++, buttons += AKTouchLeftButtons) {
        NSUInteger count = (side ? AKTouchRightButtons : AKTouchLeftButtons) - outer;
        // Both sides share one grid, as tall as the longer (left) side's inner
        // column, so that their rows are level and Jump is as low as key 0.
        // On the Duo each column has its own, as it always had.
        NSUInteger rows = duo ? count : AKTouchLeftButtons - outer;
        CGFloat inset = side ? right : left, inner = inset - width / 2, outside = inset - width * 3 / 2;
        // The outer column's two buttons stand in the grid's top rows, above
        // the Dynamic Island.
        if (outer) AKTouchColumn(buttons, outer, rows, side ? size.width - outside : outside, top, bottom, YES, NO);
        AKTouchColumn(buttons + outer, count, rows, side ? size.width - inner : inner, top, bottom, !duo, !duo);
    }
    return layout;
}

NSString *const AKZoomScaleDefaultsKey = @"AKTouchZoomScale";
NSString *const AKZoomXDefaultsKey = @"AKTouchZoomX";
NSString *const AKZoomYDefaultsKey = @"AKTouchZoomY";
CGPoint AKZoomFocusFor(CGPoint game, CGPoint screen, CGPoint middle, CGFloat scale) {
    return CGPointMake(game.x - (screen.x - middle.x) / scale, game.y - (screen.y - middle.y) / scale);
}
CGAffineTransform AKZoomTransform(CGSize size, CGFloat scale, CGPoint focus, CGRect *visible) {
    if (!(scale > 1) || !(size.width > 0) || !(size.height > 0)) {
        if (visible) *visible = CGRectMake(0, 0, MAX(0, size.width), MAX(0, size.height));
        return CGAffineTransformIdentity;
    }
    CGFloat w = size.width / scale, h = size.height / scale;
    CGFloat x = isfinite(focus.x) ? MAX(w / 2, MIN(size.width - w / 2, focus.x)) : size.width / 2;
    CGFloat y = isfinite(focus.y) ? MAX(h / 2, MIN(size.height - h / 2, focus.y)) : size.height / 2;
    if (visible) *visible = CGRectMake(x - w / 2, y - h / 2, w, h);
    // UIKit applies a view's transform about its centre: the focus lands there.
    return CGAffineTransformMake(scale, 0, 0, scale, -scale * (x - size.width / 2), -scale * (y - size.height / 2));
}

@implementation AKTouchControls {
    NSArray<UIButton *> *_columnButtons;   // in AKTouchLayout's order
    UIButton *_keyboardButton, *_trackpadButton, *_stickButton, *_jumpButton, *_escapeButton, *_tabButton, *_shiftButton, *_runButton;
    AKRunLock _runLock;
    // Reading zoom: the magnifier, the middle of the part shown (the game
    // view's coordinates), the mask that clips the enlarged game to its own
    // frame, the hint shown while adjusting, and the fingers adjusting it:
    // how many, their centre and spread (the container's coordinates).
    UIButton *_zoomButton;
    CGPoint _zoomFocus;
    CALayer *_zoomMask;
    UILabel *_zoomHint;
    unsigned _adjustFingers;
    CGPoint _adjustCentre;
    CGFloat _adjustSpread;
    BOOL _shiftHeld;
    NSArray<UIButton *> *_quickButtons;
    unsigned _quickHeld;   // bit i: the key of the held button tagged i is down
    UIView *_accessory, *_stickBase, *_stickKnob;
    NSTimer *_holdTimer;
    AKTrackpad _pad;
    BOOL _linearPointer;
    AKTouchCamera _camera;
    BOOL _cameraProfile;   // the profile asks for camera mode: the hand button switches modes
    AKStick _stick;
    // UIKit keeps a touch's object for its lifetime. The stick's touch, and
    // left-half touches that arrive while it is held, never reach the trackpad.
    __weak UITouch *_stickTouch;
    NSHashTable<UITouch *> *_ignoredTouches;
    // A click lasts long enough for a game that polls the buttons once a
    // frame: a release sooner than that after its press waits here.
    NSTimeInterval _pressedAt[3];
    NSTimer *_release[3];
    // What iOS reported for the gesture in progress, for the log: sizes and
    // times only (when the first movement came and how large its steps were).
    struct { BOOL active; NSTimeInterval began, firstMove, last; CGPoint origin, previous; double reach, steps[6]; unsigned count, peak; } _trace;
    unsigned _traceReports;
}

static const NSTimeInterval AKTouchClickTime = 0.06;
- (void)flushReleases {
    for (unsigned button = 0; button < 3; button++) {
        if (!_release[button]) continue;
        [_release[button] invalidate]; _release[button] = nil;
        [self.delegate touchButton:button pressed:NO];
    }
}
- (void)button:(unsigned)button pressed:(BOOL)pressed {
    if (button > 2) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime, held = now - _pressedAt[button];
    if (pressed || held >= AKTouchClickTime) {
        [self flushReleases];
        if (pressed) _pressedAt[button] = now;
        [self.delegate touchButton:button pressed:pressed];
        return;
    }
    if (_release[button]) return;
    __weak AKTouchControls *weakSelf = self;
    _release[button] = [NSTimer timerWithTimeInterval:AKTouchClickTime - held repeats:NO block:^(NSTimer *timer) {
        (void)timer;
        AKTouchControls *controls = weakSelf;
        if (!controls || !controls->_release[button]) return;
        controls->_release[button] = nil;
        [controls.delegate touchButton:button pressed:NO];
    }];
    [NSRunLoop.mainRunLoop addTimer:_release[button] forMode:NSRunLoopCommonModes];
}

static void AKEmitTouch(void *context, AKTrackpadAction action, double x, double y, unsigned button) {
    AKTouchControls *controls = (__bridge AKTouchControls *)context;
    switch (action) {
        // A click still waiting for its release ends before the pointer moves on.
        case AKTrackpadMove: [controls flushReleases]; [controls.delegate touchMoveBy:CGPointMake(x, y)]; break;
        case AKTrackpadScroll: [controls flushReleases]; [controls.delegate touchScrollBy:CGPointMake(x, y)]; break;
        case AKTrackpadDown: [controls button:button pressed:YES]; break;
        case AKTrackpadUp: [controls button:button pressed:NO]; break;
        case AKTrackpadPoint: [controls flushReleases]; [controls.delegate touchPointAt:CGPointMake(x, y)]; break;
    }
}

// The stick's keys go through the run lock, which may hold forward itself.
static void AKEmitStickKey(void *context, unsigned direction, bool pressed);
static void AKEmitStick(void *context, unsigned direction, bool pressed) {
    AKTouchControls *controls = (__bridge AKTouchControls *)context;
    [controls stickDirection:direction pressed:pressed];
}
// macOS key codes and characters of a US keyboard's W, A, S and D.
static void AKEmitStickKey(void *context, unsigned direction, bool pressed) {
    AKTouchControls *controls = (__bridge AKTouchControls *)context;
    unsigned short code = direction == AKStickUp ? 13 : direction == AKStickLeft ? 0 : direction == AKStickDown ? 1 : 2;
    NSString *characters = direction == AKStickUp ? @"w" : direction == AKStickLeft ? @"a" : direction == AKStickDown ? @"s" : @"d";
    [controls.delegate touchKey:code characters:characters pressed:pressed];
}

// Buttons that hold a key while touched, by tag: macOS key codes of a US
// keyboard's 1 to 9 and 0, then Space (Jump), Escape and Tab.
static const unsigned short AKQuickKeyCodes[] = {18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 49, 53, 48};
enum { AKJumpTag = 10, AKEscapeTag, AKTabTag, AKShiftTag };
static NSString *AKQuickKeyCharacters(NSInteger index) {
    if (index >= AKJumpTag) return @[@" ", @"\x1b", @"\t"][index - AKJumpTag];
    return [NSString stringWithFormat:@"%ld", (long)(index + 1) % 10];
}

+ (BOOL)enabled {
    NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:AKTouchControlsDefaultsKey];
    return [saved isKindOfClass:NSNumber.class] ? saved.boolValue :
        UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
}

- (UIButton *)buttonWithSymbol:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.45];
    button.layer.cornerRadius = 22;
    button.layer.borderWidth = 0.5;
    button.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.4].CGColor;
    button.accessibilityLabel = label;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:button];
    return button;
}

- (UIButton *)heldKeyButtonWithSymbol:(NSString *)symbol label:(NSString *)label tag:(NSInteger)tag {
    UIButton *button = [self buttonWithSymbol:symbol label:label action:@selector(quickKeyUp:)];
    button.tag = tag;
    [button addTarget:self action:@selector(quickKeyDown:) forControlEvents:UIControlEventTouchDown];
    [button addTarget:self action:@selector(quickKeyUp:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    return button;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.layer.zPosition = 100001;
        _ignoredTouches = [NSHashTable weakObjectsHashTable];
        _stickButton = [self buttonWithSymbol:@"dpad" label:@"Enable movement stick" action:@selector(toggleStick)];
        _stickButton.accessibilityIdentifier = @"tolkara.stick";
        _stickButton.accessibilityHint = @"A touch on the left half becomes a stick for W, A, S and D; the right half is the trackpad.";
        _keyboardButton = [self buttonWithSymbol:@"keyboard" label:@"Show keyboard" action:@selector(toggleKeyboard)];
        _keyboardButton.accessibilityIdentifier = @"tolkara.keyboard";
        const char *mode = getenv("TOLKARA_TOUCH_MODE");
        _cameraProfile = mode && !strcmp(mode, "camera");
        _trackpadButton = [self buttonWithSymbol:@"hand.draw" label:@"Enable touch trackpad" action:@selector(toggleTrackpad)];
        _trackpadButton.accessibilityIdentifier = @"tolkara.trackpad";
        _trackpadButton.accessibilityHint = @"One finger moves the pointer; tap to click. Double-tap and hold for the right button, or with Shift held for a left drag. Hold one finger or tap two for right click. Two fingers scroll. Three fingers tap for middle click. Long-press this button for mouse buttons.";
        __weak AKTouchControls *weakSelf = self;
        NSMutableArray<UIAction *> *actions = [NSMutableArray new];
        NSArray<NSString *> *buttons = @[@"Left click", @"Right click", @"Middle click"];
        for (unsigned i = 0; i < buttons.count; i++) {
            [actions addObject:[UIAction actionWithTitle:buttons[i] image:nil identifier:nil handler:^(UIAction *action) {
                (void)action;
                AKTouchControls *controls = weakSelf;
                [controls cancelTouches];
                [controls.delegate touchButton:i pressed:YES];
                [controls.delegate touchButton:i pressed:NO];
            }]];
        }
        _trackpadButton.menu = [UIMenu menuWithTitle:@"Mouse buttons" children:actions];
        _stickButton.tag = _keyboardButton.tag = _trackpadButton.tag = -1;   // not key buttons
        // Keys 1 to 9 and 0 (a game's action slots), held while touched. Shown
        // only in the column layouts, which have room for them.
        NSMutableArray<UIButton *> *quick = [NSMutableArray new];
        for (NSInteger i = 0; i < 10; i++) {
            NSString *key = AKQuickKeyCharacters(i);
            UIButton *button = [self heldKeyButtonWithSymbol:[key stringByAppendingString:@".circle"]
                                                       label:[@"Key " stringByAppendingString:key] tag:i];
            button.hidden = YES;
            button.accessibilityIdentifier = [@"tolkara.key" stringByAppendingString:key];
            [quick addObject:button];
        }
        _quickButtons = quick;
        _jumpButton = [self heldKeyButtonWithSymbol:@"arrow.up" label:@"Jump" tag:AKJumpTag];
        _jumpButton.accessibilityIdentifier = @"tolkara.jump";
        _jumpButton.accessibilityHint = @"Holds Space while touched.";
        // Escape and Tab (e.g. to select a target), in the column layout only.
        _escapeButton = [self heldKeyButtonWithSymbol:@"escape" label:@"Escape" tag:AKEscapeTag];
        _escapeButton.accessibilityIdentifier = @"tolkara.escape";
        _tabButton = [self heldKeyButtonWithSymbol:@"arrow.right.to.line" label:@"Tab" tag:AKTabTag];
        _tabButton.accessibilityIdentifier = @"tolkara.tab";
        // Shift, held while touched. While it is held the touch drag uses the
        // left button (double tap and slide on the trackpad, a slide in camera
        // mode): Shift and drag moves a spell on a locked bar. Column layout only.
        _shiftButton = [self heldKeyButtonWithSymbol:@"shift" label:@"Shift" tag:AKShiftTag];
        _shiftButton.accessibilityIdentifier = @"tolkara.shift";
        _shiftButton.accessibilityHint = @"Holds Shift while touched.";
        // Run lock: holds W (forward) until tapped again. Column layout only.
        _runButton = [self buttonWithSymbol:@"figure.run" label:@"Run lock" action:@selector(toggleRunLock)];
        _runButton.accessibilityIdentifier = @"tolkara.runlock";
        _runButton.accessibilityHint = @"Holds W, forward, until tapped again: run while turning the camera or using the pointer. Pulling the stick back also stops.";
        _runButton.tag = -1;   // not a held key button
        [self updateRunButton];
        // Reading zoom: tap or hold to enlarge the part last chosen and adjust it.
        // Column layout only.
        _zoomScale = 1;
        _zoomButton = [self buttonWithSymbol:@"plus.magnifyingglass" label:@"Reading zoom" action:@selector(toggleZoom)];
        _zoomButton.accessibilityIdentifier = @"tolkara.zoom";
        _zoomButton.accessibilityHint = @"Enlarges part of the game, to read small text: pinch to zoom and drag to move, then tap the check mark. Tap again for the whole game.";
        _zoomButton.tag = -1;
        UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(zoomHeld:)];
        hold.minimumPressDuration = 0.4;
        [_zoomButton addGestureRecognizer:hold];
        [self updateZoomButton];
        _escapeButton.hidden = _tabButton.hidden = _shiftButton.hidden = _runButton.hidden = _zoomButton.hidden = YES;
        NSMutableArray<UIButton *> *columns = [NSMutableArray arrayWithObjects:_keyboardButton, _stickButton, _trackpadButton, _shiftButton, _zoomButton, nil];
        [columns addObjectsFromArray:[quick subarrayWithRange:NSMakeRange(5, 5)]];
        [columns addObjectsFromArray:@[_escapeButton, _tabButton, _runButton]];
        [columns addObjectsFromArray:[quick subarrayWithRange:NSMakeRange(0, 5)]];
        [columns addObject:_jumpButton];
        _columnButtons = columns;
        _linearPointer = !AKPointerAccelerationEnabled();
        NSNumber *saved = [NSUserDefaults.standardUserDefaults objectForKey:AKTouchTrackpadDefaultsKey];
        BOOL phone = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
        // Camera mode needs the controls to take touches; it starts in camera
        // mode unless cursor mode was chosen last time.
        _cursorMode = !_cameraProfile || [NSUserDefaults.standardUserDefaults boolForKey:AKTouchCursorModeDefaultsKey];
        self.trackpadEnabled = _cameraProfile || (saved ? saved.boolValue : phone);
        NSNumber *savedStick = [NSUserDefaults.standardUserDefaults objectForKey:AKTouchStickDefaultsKey];
        self.stickEnabled = self.trackpadEnabled && (savedStick ? savedStick.boolValue : phone);
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(suspendInput:) name:UIApplicationWillResignActiveNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(windowResigned:) name:UIWindowDidResignKeyNotification object:nil];
        // iOS hides its keyboard while a hardware keyboard is connected (a
        // Bluetooth one, or a Mac's through Device Hub); log when that changes.
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(hardwareKeyboardChanged:) name:GCKeyboardDidConnectNotification object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(hardwareKeyboardChanged:) name:GCKeyboardDidDisconnectNotification object:nil];
    }
    return self;
}

// The gaps between the buttons belong to the game.
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    (void)event;
    for (UIView *button in self.subviews)
        if ([button isKindOfClass:UIButton.class] && !button.hidden && CGRectContainsPoint(button.frame, point)) return YES;
    return NO;
}
- (BOOL)vertical { return _layout.columns > 0; }
- (void)setLayout:(AKTouchLayout)layout {
    if (!memcmp(&_layout, &layout, sizeof layout)) return;
    _layout = layout;
    [self releaseQuickKeys];
    [self endZoom];   // the game's view is about to change size
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!self.vertical) {
        for (UIView *button in self.subviews) button.layer.cornerRadius = 22;
        _jumpButton.frame = CGRectMake(0, 0, 44, 44);
        _stickButton.frame = CGRectMake(52, 0, 44, 44);
        _trackpadButton.frame = CGRectMake(104, 0, 44, 44);
        _keyboardButton.frame = CGRectMake(156, 0, 44, 44);
        for (UIButton *button in _quickButtons) button.hidden = YES;
        _escapeButton.hidden = _tabButton.hidden = _shiftButton.hidden = _runButton.hidden = _zoomButton.hidden = YES;
        [self quickKeyUp:_shiftButton];
        self.runLocked = NO;   // no button to turn it off
        [self endZoom];
        return;
    }
    // The columns stand where the layout put them, whatever this view's
    // height, and a button that reaches below their lower limit is hidden.
    // While the iOS keyboard is open, this view's bottom edge is the
    // keyboard's top, and that is the limit; the keyboard button, at the top,
    // stays. Only while it is open: UIKit can leave that edge raised after
    // the keyboard has closed.
    CGFloat limit = self.keyboardVisible ? MIN(self.bounds.size.height, _layout.bottom) : _layout.bottom;
    for (NSUInteger i = 0; i < AKTouchButtonCount; i++) {
        UIButton *button = _columnButtons[i];
        button.frame = _layout.buttons[i];
        button.layer.cornerRadius = button.frame.size.width / 2;
        BOOL fits = CGRectGetMaxY(button.frame) <= limit;
        if (!fits) [self quickKeyUp:button];
        // Under the open keyboard the run goes on (chat while running); below
        // the layout's own limit there is no button to stop it.
        if (!fits && button == _runButton && !self.keyboardVisible) self.runLocked = NO;
        if (!fits && button == _zoomButton && !self.keyboardVisible) [self endZoom];
        button.hidden = !fits;
    }
}
- (void)setShiftHeld:(BOOL)held {
    if (_shiftHeld == held) return;
    _shiftHeld = held;
    _shiftButton.tintColor = held ? UIColor.systemCyanColor : UIColor.whiteColor;
    [self.delegate touchShift:held];
}
- (void)quickKeyDown:(UIButton *)button {
    if (button.tag == AKShiftTag) { [self setShiftHeld:YES]; return; }
    if (button.tag < 0 || button.tag > AKTabTag) return;
    unsigned bit = 1u << button.tag;
    if (_quickHeld & bit) return;
    _quickHeld |= bit;
    [self.delegate touchKey:AKQuickKeyCodes[button.tag] characters:AKQuickKeyCharacters(button.tag) pressed:YES];
}
- (void)quickKeyUp:(UIButton *)button {
    if (button.tag == AKShiftTag) { [self setShiftHeld:NO]; return; }
    if (button.tag < 0 || button.tag > AKTabTag) return;
    unsigned bit = 1u << button.tag;
    if (!(_quickHeld & bit)) return;
    _quickHeld &= ~bit;
    [self.delegate touchKey:AKQuickKeyCodes[button.tag] characters:AKQuickKeyCharacters(button.tag) pressed:NO];
}
- (void)releaseQuickKeys {
    for (UIButton *button in _quickButtons) [self quickKeyUp:button];
    for (UIButton *button in @[_jumpButton, _escapeButton, _tabButton, _shiftButton]) [self quickKeyUp:button];
}
- (void)stickDirection:(unsigned)direction pressed:(BOOL)pressed {
    AKRunLockStick(&_runLock, direction, pressed, AKEmitStickKey, (__bridge void *)self);
    if (!_runLock.locked && _runLocked) { _runLocked = NO; [self updateRunButton]; }
}
- (void)setRunLocked:(BOOL)locked {
    if (_runLocked == locked) return;
    _runLocked = locked;
    AKRunLockSet(&_runLock, locked, AKEmitStickKey, (__bridge void *)self);
    [self updateRunButton];
    AKLog(@"touch run lock %s", locked ? "on" : "off");
}
- (void)toggleRunLock { self.runLocked = !self.runLocked; }
- (void)updateRunButton {
    _runButton.tintColor = _runLocked ? UIColor.systemCyanColor : UIColor.whiteColor;
    _runButton.accessibilityValue = _runLocked ? @"On" : @"Off";
}
// Reading zoom. The game's view itself is enlarged (its transform), so UIKit
// reports touches and the pointer in its own coordinates, under the finger,
// and the game, which draws and is told its whole display, needs nothing.
// Only where the controls stand beside it, in its container: in the view
// itself they would be enlarged with it.
- (BOOL)canZoom {
    UIView *host = self.gameView;
    return host && self.superview && self.superview != host && self.vertical;
}
// The remembered zoom, if any, for a game view of this size.
- (BOOL)savedZoom:(CGFloat *)scale focus:(CGPoint *)focus size:(CGSize)size {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSNumber *s = [defaults objectForKey:AKZoomScaleDefaultsKey], *x = [defaults objectForKey:AKZoomXDefaultsKey], *y = [defaults objectForKey:AKZoomYDefaultsKey];
    if (![s isKindOfClass:NSNumber.class] || ![x isKindOfClass:NSNumber.class] || ![y isKindOfClass:NSNumber.class]) return NO;
    double sv = s.doubleValue, xv = x.doubleValue, yv = y.doubleValue;
    if (!(sv >= AKZoomMinScale && sv <= AKZoomMaxScale) || !(xv >= 0 && xv <= 1) || !(yv >= 0 && yv <= 1)) return NO;
    *scale = sv; *focus = CGPointMake(xv * size.width, yv * size.height);
    return YES;
}
- (void)saveZoom {
    CGSize size = self.gameView.bounds.size;
    if (_zoomScale <= 1 || !(size.width > 0) || !(size.height > 0)) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:@(_zoomScale) forKey:AKZoomScaleDefaultsKey];
    [defaults setObject:@(_zoomFocus.x / size.width) forKey:AKZoomXDefaultsKey];
    [defaults setObject:@(_zoomFocus.y / size.height) forKey:AKZoomYDefaultsKey];
}
// Enlarges the part last chosen, or the middle at the first scale. Returns
// whether one had been chosen.
- (BOOL)zoomToSaved {
    CGSize size = self.gameView.bounds.size;
    CGFloat scale = AKZoomDefaultScale;
    CGPoint focus = CGPointMake(size.width / 2, size.height / 2);
    BOOL saved = [self savedZoom:&scale focus:&focus size:size];
    BOOL was = _zoomScale > 1;
    _zoomScale = scale; _zoomFocus = focus;
    [self applyZoom];
    if (!was) AKLog(@"reading zoom on scale=%.2f", _zoomScale);
    return saved;
}
- (void)toggleZoom {
    if (_zoomAdjusting) { [self finishAdjusting]; return; }
    if (_zoomScale > 1) { [self endZoom]; return; }
    if (![self canZoom]) return;
    // Back to the zoom last kept, ready to adjust: a tap of the check mark keeps it as it is.
    [self zoomToSaved];
    [self startAdjusting];
}
- (void)zoomHeld:(UILongPressGestureRecognizer *)hold {
    if (hold.state == UIGestureRecognizerStateBegan) [self adjustZoom];
}
- (void)adjustZoom {
    if (_zoomAdjusting || ![self canZoom]) return;
    if (_zoomScale <= 1) [self zoomToSaved];
    [self startAdjusting];
}
// Adjusting needs the game's touches, which the controls see in trackpad mode only.
- (void)startAdjusting {
    if (_zoomScale <= 1 || !self.trackpadEnabled) return;
    [self cancelTouches];
    _zoomAdjusting = YES;
    _adjustFingers = 0;
    [self updateZoomButton];
}
- (void)finishAdjusting {
    if (!_zoomAdjusting) return;
    _zoomAdjusting = NO;
    [self saveZoom];
    [self updateZoomButton];
}
- (void)zoomAt:(CGPoint)point {
    if (![self canZoom]) return;
    CGFloat scale = AKZoomDefaultScale;
    CGPoint ignored;
    [self savedZoom:&scale focus:&ignored size:self.gameView.bounds.size];
    BOOL was = _zoomScale > 1;
    _zoomScale = scale;
    _zoomFocus = point;
    [self applyZoom];
    if (!was) AKLog(@"reading zoom on scale=%.2f", _zoomScale);
}
- (void)endZoom {
    BOOL was = _zoomScale > 1;
    [self finishAdjusting];
    _zoomScale = 1;
    [self applyZoom];
    if (was) AKLog(@"reading zoom off");
}
- (void)applyZoom {
    UIView *host = self.gameView;
    if (host && _zoomScale > 1) {
        CGRect visible;
        host.transform = AKZoomTransform(host.bounds.size, _zoomScale, _zoomFocus, &visible);
        _zoomFocus = CGPointMake(CGRectGetMidX(visible), CGRectGetMidY(visible));
        if (!_zoomMask) { _zoomMask = [CALayer layer]; _zoomMask.backgroundColor = UIColor.blackColor.CGColor; }
        [CATransaction begin]; [CATransaction setDisableActions:YES];
        _zoomMask.frame = visible;   // in the view's own coordinates: enlarged with it to its frame
        host.layer.mask = _zoomMask;
        [CATransaction commit];
    } else if (host && (!CGAffineTransformIsIdentity(host.transform) || host.layer.mask == _zoomMask)) {
        host.transform = CGAffineTransformIdentity;
        if (host.layer.mask == _zoomMask) host.layer.mask = nil;
    }
    // A stick drawn in the game's view keeps its size and place on the screen.
    if (_stickBase) [self drawStick];
    [self updateZoomButton];
}
// Pinch and drag, as on a map: the point of the game under the fingers'
// centre stays under it while they move apart, together or along.
- (void)zoomFingers:(unsigned)fingers at:(CGPoint)centre spread:(CGFloat)spread {
    if (!_zoomAdjusting || _zoomScale <= 1) return;
    UIView *host = self.gameView, *container = host.superview;
    if (fingers != _adjustFingers) {
        _adjustFingers = fingers; _adjustCentre = centre; _adjustSpread = spread;
        if (!fingers) [self saveZoom];
        return;
    }
    if (!fingers || !container) return;
    CGPoint game = [container convertPoint:_adjustCentre toView:host];
    CGFloat scale = _zoomScale;
    if (fingers >= 2 && _adjustSpread > 8 && spread > 8)
        scale = MAX(AKZoomMinScale, MIN(AKZoomMaxScale, scale * spread / _adjustSpread));
    _zoomScale = scale;
    _zoomFocus = AKZoomFocusFor(game, centre, host.center, scale);
    [self applyZoom];
    _adjustCentre = centre; _adjustSpread = spread;
}
- (void)updateZoomButton {
    BOOL zoomed = _zoomScale > 1;
    _zoomButton.tintColor = _zoomAdjusting ? UIColor.systemYellowColor : zoomed ? UIColor.systemCyanColor : UIColor.whiteColor;
    NSString *symbol = _zoomAdjusting ? @"checkmark" : zoomed ? @"minus.magnifyingglass" : @"plus.magnifyingglass";
    [_zoomButton setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    _zoomButton.accessibilityValue = _zoomAdjusting ? @"Adjusting" : zoomed ? [NSString stringWithFormat:@"%.1f times", _zoomScale] : @"Off";
    if (_zoomAdjusting && !_zoomHint) {
        _zoomHint = [UILabel new];
        _zoomHint.text = @"Pinch to zoom · Drag to move · Tap ✓ when done";
        _zoomHint.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _zoomHint.textColor = UIColor.whiteColor;
        _zoomHint.textAlignment = NSTextAlignmentCenter;
        _zoomHint.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:0.6];
        _zoomHint.layer.cornerRadius = 15;
        _zoomHint.clipsToBounds = YES;
        _zoomHint.userInteractionEnabled = NO;
        [self addSubview:_zoomHint];
    }
    _zoomHint.hidden = !_zoomAdjusting;
    if (_zoomAdjusting) {
        CGSize fit = [_zoomHint sizeThatFits:CGSizeMake(CGFLOAT_MAX, 30)];
        CGRect game = _layout.game;
        _zoomHint.frame = CGRectMake(floor(CGRectGetMidX(game) - (fit.width + 28) / 2), 12, fit.width + 28, 30);
    }
}
// A point of the game's view as it appears on the screen, as though it were
// not enlarged (the stick's coordinates), and back.
- (CGPoint)unzoomedPoint:(CGPoint)point {
    UIView *host = self.gameView ?: self.superview;
    if (_zoomScale <= 1 || !host) return point;
    CGPoint mid = CGPointMake(host.bounds.size.width / 2, host.bounds.size.height / 2);
    CGPoint d = CGPointApplyAffineTransform(CGPointMake(point.x - mid.x, point.y - mid.y), host.transform);
    return CGPointMake(mid.x + d.x, mid.y + d.y);
}
- (CGPoint)zoomedPoint:(CGPoint)point {
    UIView *host = self.gameView ?: self.superview;
    if (_zoomScale <= 1 || !host) return point;
    CGPoint mid = CGPointMake(host.bounds.size.width / 2, host.bounds.size.height / 2);
    CGPoint d = CGPointApplyAffineTransform(CGPointMake(point.x - mid.x, point.y - mid.y), CGAffineTransformInvert(host.transform));
    return CGPointMake(mid.x + d.x, mid.y + d.y);
}
- (void)setStickEnabled:(BOOL)enabled {
    [self cancelTouches];
    _stickEnabled = enabled;
    _stickButton.tintColor = enabled ? UIColor.systemCyanColor : UIColor.whiteColor;
    _stickButton.accessibilityLabel = enabled ? @"Disable movement stick" : @"Enable movement stick";
    _stickButton.accessibilityValue = enabled ? @"On" : @"Off";
    if (enabled && !self.trackpadEnabled) self.trackpadEnabled = YES;
}
- (void)toggleStick {
    self.stickEnabled = !self.stickEnabled;
    [NSUserDefaults.standardUserDefaults setBool:self.stickEnabled forKey:AKTouchStickDefaultsKey];
    [NSUserDefaults.standardUserDefaults setBool:self.trackpadEnabled forKey:AKTouchTrackpadDefaultsKey];
}
- (void)setTrackpadEnabled:(BOOL)enabled {
    [self cancelTouches];
    _trackpadEnabled = enabled;
    if (!enabled && self.stickEnabled) self.stickEnabled = NO;
    [self updateTrackpadButton];
    [self.delegate touchTrackpadChanged:enabled];
}
- (void)setCursorMode:(BOOL)cursorMode {
    [self cancelTouches];
    _cursorMode = cursorMode;
    [self updateTrackpadButton];
    // The host draws a pointer in cursor mode only.
    [self.delegate touchTrackpadChanged:self.trackpadEnabled];
}
// For a camera-mode game the hand button shows the mode: a camera while
// touches turn the camera, a cyan pointer in cursor mode.
- (void)updateTrackpadButton {
    if (_cameraProfile) {
        [_trackpadButton setImage:[UIImage systemImageNamed:_cursorMode ? @"cursorarrow" : @"rotate.3d"] forState:UIControlStateNormal];
        _trackpadButton.tintColor = _cursorMode ? UIColor.systemCyanColor : UIColor.whiteColor;
        _trackpadButton.accessibilityLabel = @"Cursor mode";
        _trackpadButton.accessibilityValue = _cursorMode ? @"On" : @"Off";
        _trackpadButton.accessibilityHint = _cursorMode ? @"One finger moves the pointer; tap to click. Turn off for camera mode." :
            @"Slide one finger to turn the camera; tap to right-click where you touch. With Shift held, slide to drag with the left button. Two fingers scroll or tap to left-click. Turn on for a pointer.";
        return;
    }
    BOOL enabled = self.trackpadEnabled;
    _trackpadButton.tintColor = enabled ? UIColor.systemCyanColor : UIColor.whiteColor;
    _trackpadButton.accessibilityLabel = enabled ? @"Disable touch trackpad" : @"Enable touch trackpad";
    _trackpadButton.accessibilityValue = enabled ? @"On" : @"Off";
}
- (void)toggleTrackpad {
    if (_cameraProfile) {
        self.cursorMode = !self.cursorMode;
        if (!self.trackpadEnabled) self.trackpadEnabled = YES;
        [NSUserDefaults.standardUserDefaults setBool:self.cursorMode forKey:AKTouchCursorModeDefaultsKey];
        return;
    }
    self.trackpadEnabled = !self.trackpadEnabled;
    [NSUserDefaults.standardUserDefaults setBool:self.trackpadEnabled forKey:AKTouchTrackpadDefaultsKey];
    [NSUserDefaults.standardUserDefaults setBool:self.stickEnabled forKey:AKTouchStickDefaultsKey];
}
- (BOOL)canBecomeFirstResponder { return YES; }
- (BOOL)keyboardVisible { return self.isFirstResponder; }
- (BOOL)becomeFirstResponder {
    BOOL accepted = [super becomeFirstResponder];
    [self updateKeyboardButton];
    return accepted;
}
- (BOOL)resignFirstResponder {
    BOOL accepted = [super resignFirstResponder];
    [self updateKeyboardButton];
    return accepted;
}
- (void)updateKeyboardButton {
    [_keyboardButton setImage:[UIImage systemImageNamed:self.keyboardVisible ? @"keyboard.chevron.compact.down" : @"keyboard"] forState:UIControlStateNormal];
    _keyboardButton.accessibilityLabel = self.keyboardVisible ? @"Hide keyboard" : @"Show keyboard";
    [self setNeedsLayout];   // the columns' buttons under the keyboard hide and return
}
- (void)toggleKeyboard {
    [self cancelTouches];
    if (self.keyboardVisible) { [self dismissKeyboard]; return; }
    BOOL accepted = [self becomeFirstResponder];
    // Whether the keyboard itself appears is iOS's choice: with a hardware
    // keyboard connected it shows only the row above it. No text is logged.
    AKLog(@"software keyboard requested accepted=%d window_key=%d hardware_keyboard=%d",
          accepted, self.window.isKeyWindow, GCKeyboard.coalescedKeyboard != nil);
    __weak AKTouchControls *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC * 6 / 10), dispatch_get_main_queue(), ^{
        AKTouchControls *controls = weakSelf;
        if (controls) AKLog(@"software keyboard first_responder=%d height=%.0f", controls.isFirstResponder,
                            controls.superview.keyboardLayoutGuide.layoutFrame.size.height);
    });
}
- (void)dismissKeyboard {
    if (self.isFirstResponder) {
        [self resignFirstResponder];
        [(self.gameView ?: self.superview) becomeFirstResponder];
    }
}
// The guest owns the text and selection. Do not cache account/password text
// or claim knowledge of its editing range. Always allow a backspace request.
- (BOOL)hasText { return YES; }
- (void)insertText:(NSString *)text { [self.delegate touchInsertText:text]; }
- (void)deleteBackward { [self.delegate touchSpecialKey:51 characters:@"\x7f"]; }
- (UITextAutocapitalizationType)autocapitalizationType { return UITextAutocapitalizationTypeNone; }
- (UITextAutocorrectionType)autocorrectionType { return UITextAutocorrectionTypeNo; }
- (UITextSpellCheckingType)spellCheckingType { return UITextSpellCheckingTypeNo; }
- (UITextSmartQuotesType)smartQuotesType { return UITextSmartQuotesTypeNo; }
- (UITextSmartDashesType)smartDashesType { return UITextSmartDashesTypeNo; }
- (UITextSmartInsertDeleteType)smartInsertDeleteType { return UITextSmartInsertDeleteTypeNo; }
- (UIKeyboardType)keyboardType { return UIKeyboardTypeDefault; }
- (UIReturnKeyType)returnKeyType { return UIReturnKeyDefault; }
- (BOOL)isSecureTextEntry { return YES; }

- (UIView *)inputAccessoryView {
    if (!_accessory) {
        UIStackView *row = [[UIStackView alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
        row.distribution = UIStackViewDistributionFillEqually;
        row.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.96];
        NSArray<NSString *> *titles = @[@"Esc", @"Tab", @"←", @"→", @"↵", @"⌄"];
        for (NSUInteger i = 0; i < titles.count; i++) {
            // Paste stands between the arrows and Return.
            if (i == 4) [row addArrangedSubview:[self pasteCell]];
            UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
            button.tag = (NSInteger)i;
            button.tintColor = UIColor.whiteColor;
            [button setTitle:titles[i] forState:UIControlStateNormal];
            button.accessibilityLabel = @[@"Escape", @"Tab", @"Left arrow", @"Right arrow", @"Return", @"Hide keyboard"][i];
            [button addTarget:self action:@selector(accessoryKey:) forControlEvents:UIControlEventTouchUpInside];
            [row addArrangedSubview:button];
        }
        _accessory = row;
    }
    return _accessory;
}
// Paste: the system's own paste button, which the user taps, so iOS asks no
// permission and Tolkara reads the clipboard only then. Its text is typed as
// if from this keyboard: no Return or Tab (AKPastedText), nothing kept or logged.
- (UIView *)pasteCell {
    self.pasteConfiguration = [[UIPasteConfiguration alloc] initWithAcceptableTypeIdentifiers:@[@"public.utf8-plain-text", @"public.plain-text"]];
    UIPasteControlConfiguration *configuration = [UIPasteControlConfiguration new];
    configuration.displayMode = UIPasteControlDisplayModeIconOnly;
    configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    configuration.baseForegroundColor = UIColor.whiteColor;
    configuration.baseBackgroundColor = [UIColor colorWithWhite:0.28 alpha:1];
    UIPasteControl *paste = [[UIPasteControl alloc] initWithConfiguration:configuration];
    paste.target = self;
    paste.accessibilityIdentifier = @"tolkara.paste";
    paste.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *cell = [UIView new];
    [cell addSubview:paste];
    [NSLayoutConstraint activateConstraints:@[
        [paste.centerXAnchor constraintEqualToAnchor:cell.centerXAnchor],
        [paste.centerYAnchor constraintEqualToAnchor:cell.centerYAnchor],
        [paste.widthAnchor constraintEqualToConstant:40], [paste.heightAnchor constraintEqualToConstant:36]]];
    return cell;
}
- (BOOL)canPasteItemProviders:(NSArray<NSItemProvider *> *)providers {
    for (NSItemProvider *provider in providers) if ([provider canLoadObjectOfClass:NSString.class]) return YES;
    return NO;
}
- (void)pasteItemProviders:(NSArray<NSItemProvider *> *)providers {
    for (NSItemProvider *provider in providers) {
        if (![provider canLoadObjectOfClass:NSString.class]) continue;
        __weak AKTouchControls *weakSelf = self;
        [provider loadObjectOfClass:NSString.class completionHandler:^(id<NSItemProviderReading> object, NSError *error) {
            (void)error;
            NSString *text = AKPastedText((NSString *)object);
            if (text.length) dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf insertText:text]; });
        }];
        return;
    }
}
- (void)accessoryKey:(UIButton *)button {
    if (button.tag == 5) { [self dismissKeyboard]; return; }
    const unsigned short codes[] = {53, 48, 123, 124, 36};
    NSArray<NSString *> *characters = @[@"\x1b", @"\t", @"\uF702", @"\uF703", @"\r"];
    if (button.tag >= 0 && button.tag < 5) [self.delegate touchSpecialKey:codes[button.tag] characters:characters[button.tag]];
}

- (void)processTouches:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!self.trackpadEnabled) return;
    for (UITouch *touch in touches) if (touch.phase == UITouchPhaseCancelled) [self cancelTouches];
    // UIKit can report one event's touches to several handlers (began and
    // moved), so the same event may arrive twice; each step is idempotent.
    UIView *host = self.gameView ?: self.superview;
    // Adjusting the zoom: touches on the game only pinch and drag it.
    if (_zoomAdjusting) {
        UIView *space = host.superview ?: host;
        CGPoint points[16];
        unsigned fingers = 0;
        CGPoint centre = CGPointZero;
        for (UITouch *touch in event.allTouches) {
            if (touch.type != UITouchTypeDirect || touch.view != host || fingers == 16) continue;
            if (touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled) continue;
            points[fingers] = [touch locationInView:space];
            centre.x += points[fingers].x; centre.y += points[fingers].y; fingers++;
        }
        CGFloat spread = 0;
        if (fingers) {
            centre.x /= fingers; centre.y /= fingers;
            for (unsigned i = 0; i < fingers; i++) spread += hypot(points[i].x - centre.x, points[i].y - centre.y);
            spread /= fingers;
        }
        [self zoomFingers:fingers at:centre spread:spread];
        // A finger still down when adjusting ends never reaches the game.
        for (UITouch *touch in event.allTouches)
            if (touch.phase != UITouchPhaseEnded && touch.phase != UITouchPhaseCancelled) [_ignoredTouches addObject:touch];
        return;
    }
    unsigned count = 0;
    CGPoint center = CGPointZero;
    for (UITouch *touch in event.allTouches) {
        if (touch.type != UITouchTypeDirect || touch.view != host) continue;
        BOOL over = touch.phase == UITouchPhaseEnded || touch.phase == UITouchPhaseCancelled;
        CGPoint point = [touch locationInView:host];
        // The stick goes by where the finger is on the screen, enlarged or not:
        // the left half of the game's frame, its reach in screen points.
        CGPoint screen = [self unzoomedPoint:point];
        if (touch == _stickTouch) {
            [self stickPhase:touch.phase at:screen];
            if (over) _stickTouch = nil;
            continue;
        }
        if ([_ignoredTouches containsObject:touch]) {
            if (over) [_ignoredTouches removeObject:touch];
            continue;
        }
        if (over) continue;
        // Where a touch lands decides its half for the rest of its life.
        if (touch.phase == UITouchPhaseBegan && self.stickEnabled && screen.x < host.bounds.size.width / 2) {
            if (_stickTouch) [_ignoredTouches addObject:touch];
            else { _stickTouch = touch; [self stickPhase:UITouchPhaseBegan at:screen]; }
            continue;
        }
        center.x += point.x; center.y += point.y; count++;
    }
    if (count) { center.x /= count; center.y /= count; }
    [self padFingers:count at:center time:event.timestamp];
}
// One line per gesture for the first of a session: how long after landing
// iOS reported the first movement, how large that and the next steps were,
// and how far the gesture went. Sizes in points and times only.
- (void)traceFingers:(unsigned)fingers at:(CGPoint)center time:(NSTimeInterval)time {
    if (_traceReports >= 300) return;
    if (!fingers) {
        if (!_trace.active) return;
        NSMutableString *steps = [NSMutableString new];
        for (unsigned i = 0; i < MIN(_trace.count, 6u); i++) [steps appendFormat:@"%s%.1f", i ? "," : "", _trace.steps[i]];
        _traceReports++;
        AKLog(@"touch gesture mode=%s fingers=%u ms=%.0f first_move_ms=%.0f steps=%u first=[%@] reach=%.0f",
              _cursorMode ? "cursor" : "camera", _trace.peak, (time - _trace.began) * 1000,
              _trace.count ? (_trace.firstMove - _trace.began) * 1000 : -1, _trace.count, steps, _trace.reach);
        _trace.active = NO;
        return;
    }
    if (!_trace.active) {
        memset(&_trace, 0, sizeof _trace);
        _trace.active = YES; _trace.began = time; _trace.origin = _trace.previous = center;
    }
    if (fingers != _trace.peak && fingers > _trace.peak) { _trace.peak = fingers; _trace.previous = center; return; }
    double step = hypot(center.x - _trace.previous.x, center.y - _trace.previous.y);
    _trace.previous = center;
    if (!(step > 0) || fingers != _trace.peak) return;
    if (!_trace.count) _trace.firstMove = time;
    if (_trace.count < 6) _trace.steps[_trace.count] = step;
    _trace.count++;
    _trace.reach = MAX(_trace.reach, hypot(center.x - _trace.origin.x, center.y - _trace.origin.y));
}
- (void)padFingers:(unsigned)fingers at:(CGPoint)center time:(NSTimeInterval)time {
    [self traceFingers:fingers at:center time:time];
    if (!_cursorMode) {
        if (!fingers && !_camera.fingers) return;
        // A camera drag presses the right button in the middle of the game.
        UIView *host = self.gameView ?: self.superview;
        _camera.anchored = host != nil;
        _camera.anchorX = host.bounds.size.width / 2; _camera.anchorY = host.bounds.size.height / 2;
        _camera.left = _shiftHeld;
        AKTouchCameraUpdate(&_camera, fingers, center.x, center.y, time, AKEmitTouch, (__bridge void *)self);
        return;
    }
    if (!fingers && !_pad.fingers && !_pad.dragging) return;
    _pad.leftDrag = _shiftHeld;
    _pad.linear = _linearPointer;
    AKTrackpadUpdate(&_pad, fingers, center.x, center.y, time, AKEmitTouch, (__bridge void *)self);
    [_holdTimer invalidate]; _holdTimer = nil;
    if (_pad.fingers && !_pad.blocked && !_pad.lifting && !_pad.dragging && _pad.reach <= 8) {
        __weak AKTouchControls *weakSelf = self;
        _holdTimer = [NSTimer timerWithTimeInterval:MAX(0.01, _pad.started + 0.46 - NSProcessInfo.processInfo.systemUptime)
                                          repeats:NO block:^(NSTimer *timer) {
            (void)timer;
            AKTouchControls *controls = weakSelf;
            if (controls) AKTrackpadHold(&controls->_pad, NSProcessInfo.processInfo.systemUptime, AKEmitTouch, (__bridge void *)controls);
        }];
        [NSRunLoop.mainRunLoop addTimer:_holdTimer forMode:NSRunLoopCommonModes];
    }
}
- (UIView *)stickCircle:(CGFloat)diameter alpha:(CGFloat)alpha {
    UIView *circle = [[UIView alloc] initWithFrame:CGRectMake(0, 0, diameter, diameter)];
    circle.userInteractionEnabled = NO;
    circle.hidden = YES;
    circle.backgroundColor = [UIColor.blackColor colorWithAlphaComponent:alpha];
    circle.layer.cornerRadius = diameter / 2;
    circle.layer.borderWidth = 1;
    circle.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:0.5].CGColor;
    circle.layer.zPosition = 100001;
    return circle;
}
- (void)stickPhase:(UITouchPhase)phase at:(CGPoint)point {
    if (phase == UITouchPhaseBegan) AKStickBegin(&_stick, point.x, point.y);
    else if (phase == UITouchPhaseEnded || phase == UITouchPhaseCancelled) AKStickEnd(&_stick, AKEmitStick, (__bridge void *)self);
    else AKStickMove(&_stick, point.x, point.y, AKEmitStick, (__bridge void *)self);
    [self drawStick];
}
// Drawn under the buttons where the finger landed; it never takes touches.
- (void)drawStick {
    if (!_stickBase) {
        _stickBase = [self stickCircle:2 * AKStickRadius alpha:0.25];
        _stickKnob = [self stickCircle:48 alpha:0.45];
    }
    // In the game's view and its coordinates, below these buttons.
    UIView *host = self.gameView ?: self.superview;
    if (_stickBase.superview != host) {
        if (self.superview == host) [host insertSubview:_stickBase belowSubview:self];
        else [host addSubview:_stickBase];
        [host insertSubview:_stickKnob aboveSubview:_stickBase];
    }
    _stickBase.hidden = _stickKnob.hidden = !_stick.active;
    if (!_stick.active) return;
    // Its points are the screen's (unzoomedPoint): an enlarged view draws it
    // shrunk by as much, where the finger is.
    CGAffineTransform shrink = _zoomScale > 1 ? CGAffineTransformMakeScale(1 / _zoomScale, 1 / _zoomScale) : CGAffineTransformIdentity;
    _stickBase.transform = _stickKnob.transform = shrink;
    _stickBase.center = [self zoomedPoint:CGPointMake(_stick.originX, _stick.originY)];
    _stickKnob.center = [self zoomedPoint:CGPointMake(_stick.x, _stick.y)];
    _stickKnob.backgroundColor = _stick.directions ? [UIColor.systemCyanColor colorWithAlphaComponent:0.5] :
                                                     [UIColor.blackColor colorWithAlphaComponent:0.45];
}
- (void)cancelTouches {
    [_holdTimer invalidate]; _holdTimer = nil;
    AKTrackpadCancel(&_pad, AKEmitTouch, (__bridge void *)self);
    if (!_pad.fingers) _pad = (AKTrackpad){0};
    AKTouchCameraCancel(&_camera, AKEmitTouch, (__bridge void *)self);
    if (!_camera.fingers) _camera = (AKTouchCamera){0};
    // A stick touch that outlives a cancellation stays inert until lifted.
    if (_stickTouch) [_ignoredTouches addObject:_stickTouch];
    _stickTouch = nil;
    if (_stick.active) [self stickPhase:UITouchPhaseCancelled at:CGPointZero];
    [self flushReleases];
    _trace.active = NO;
}
- (void)hardwareKeyboardChanged:(NSNotification *)notification {
    AKLog(@"hardware keyboard %@ (any connected=%d)", [notification.name isEqual:GCKeyboardDidConnectNotification] ? @"connected" : @"disconnected",
          GCKeyboard.coalescedKeyboard != nil);
}
- (void)suspendInput:(NSNotification *)notification {
    if (self.keyboardVisible) AKLog(@"touch controls suspended reason=%@", notification ? notification.name : @"removed from window");
    [self cancelTouches];
    // A zoom stays while the app is away (to look something up); adjusting ends, kept.
    [self finishAdjusting];
    [self releaseQuickKeys];
    self.runLocked = NO;
    _pad = (AKTrackpad){0};
    _camera = (AKTouchCamera){0};
    [_ignoredTouches removeAllObjects];
    [self dismissKeyboard];
}
- (void)windowResigned:(NSNotification *)notification {
    if (notification.object == self.window) [self suspendInput:notification];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    if (!self.window) [self suspendInput:nil];
}
- (void)dealloc {
    [_holdTimer invalidate];
    for (unsigned button = 0; button < 3; button++) [_release[button] invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}
@end
