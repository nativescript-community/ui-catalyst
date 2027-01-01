#import "NSCCatalyst.h"
#import <objc/message.h>
#import <objc/runtime.h>

__attribute__((unused)) static const NSUInteger NSCCatalystModifierMask = UIKeyModifierAlphaShift | UIKeyModifierShift | UIKeyModifierControl | UIKeyModifierAlternate | UIKeyModifierCommand;

__attribute__((unused)) static inline NSUInteger NSCKindBit(NSCCatalystKind kind) {
    return ((NSUInteger)1) << (NSUInteger)kind;
}

__attribute__((unused)) static NSCCatalystPhase NSCPhaseOfState(UIGestureRecognizerState state) {
    switch (state) {
        case UIGestureRecognizerStateBegan:
            return NSCCatalystPhaseBegan;
        case UIGestureRecognizerStateChanged:
            return NSCCatalystPhaseChanged;
        default:
            return NSCCatalystPhaseEnded;
    }
}

#pragma mark Event

@interface NSCCatalystEvent ()
@property (nonatomic, readwrite) NSCCatalystKind kind;
@property (nonatomic, readwrite) NSCCatalystPhase phase;
@property (nonatomic, readwrite) CGPoint location;
@property (nonatomic, readwrite) CGFloat deltaX;
@property (nonatomic, readwrite) CGFloat deltaY;
@property (nonatomic, readwrite) CGFloat scale;
@property (nonatomic, readwrite) CGFloat scaleDelta;
@property (nonatomic, readwrite) CGFloat rotation;
@property (nonatomic, readwrite) CGFloat rotationDelta;
@property (nonatomic, readwrite) BOOL precise;
@property (nonatomic, readwrite) BOOL inertia;
@property (nonatomic, readwrite) NSUInteger modifiers;
@property (nonatomic, readwrite) NSInteger clickCount;
@end

@implementation NSCCatalystEvent
- (instancetype)init {
    if ((self = [super init])) {
        _scale = 1;
        _scaleDelta = 1;
    }
    return self;
}
@end

#pragma mark AppKit through the runtime

#if TARGET_OS_MACCATALYST
// AppKit is loaded in a Catalyst app but its headers are not available: NSEvent, NSScreen and NSWindow through the runtime.
// Their structs are read through key-value coding, which is the same on arm64 and x86_64 (a struct return of objc_msgSend is not).
static const unsigned long long NSCEventMaskRightMouseDown = 1ULL << 3;
static const unsigned long long NSCEventMaskRightMouseUp = 1ULL << 4;
static const unsigned long long NSCEventMaskRightMouseDragged = 1ULL << 7;
static const unsigned long long NSCEventMaskFlagsChanged = 1ULL << 12;
static const unsigned long long NSCEventMaskScrollWheel = 1ULL << 22;
static const NSUInteger NSCEventTypeRightMouseDown = 3;
static const NSUInteger NSCEventTypeRightMouseUp = 4;
// NSEventPhaseBegan | NSEventPhaseStationary | NSEventPhaseChanged: the trackpad coasts
static const NSUInteger NSCEventPhaseCoasting = 1 | 2 | 4;

static BOOL NSCStructForKey(id object, NSString *key, void *out, size_t size) {
    @try {
        id value = [object valueForKey:key];
        if (![value isKindOfClass:[NSValue class]]) {
            return NO;
        }
        NSUInteger valueSize = 0;
        NSGetSizeAndAlignment([(NSValue *)value objCType], &valueSize, NULL);
        if (valueSize != size) {
            return NO;
        }
        [(NSValue *)value getValue:out size:size];
        return YES;
    } @catch (NSException *exception) {
        return NO;
    }
}

// an AppKit window point (origin bottom left, AppKit points) in the UIKit window, which may be scaled
static BOOL NSCUIKitWindowPoint(id event, UIWindow *window, CGPoint *out) {
    id nsWindow = nil;
    @try {
        nsWindow = [event valueForKey:@"window"];
    } @catch (NSException *exception) {
        return NO;
    }
    id contentView = nil;
    @try {
        contentView = nsWindow ? [nsWindow valueForKey:@"contentView"] : nil;
    } @catch (NSException *exception) {
        return NO;
    }
    CGRect content;
    CGPoint point;
    if (!contentView || !NSCStructForKey(contentView, @"frame", &content, sizeof(content)) || !NSCStructForKey(event, @"locationInWindow", &point, sizeof(point))) {
        return NO;
    }
    CGFloat ratio = content.size.width > 0 ? window.bounds.size.width / content.size.width : 1;
    *out = CGPointMake(point.x * ratio, (content.size.height - point.y) * ratio);
    return YES;
}

static NSUInteger NSCEventModifiers(id event) {
    return ((NSUInteger (*)(id, SEL))objc_msgSend)(event, NSSelectorFromString(@"modifierFlags")) & NSCCatalystModifierMask;
}

static id NSCAddMonitor(unsigned long long mask, id (^block)(id)) {
    return ((id (*)(id, SEL, unsigned long long, id))objc_msgSend)(NSClassFromString(@"NSEvent"), NSSelectorFromString(@"addLocalMonitorForEventsMatchingMask:handler:"), mask, block);
}

static void NSCRemoveMonitor(id monitor) {
    if (monitor) {
        ((void (*)(id, SEL, id))objc_msgSend)(NSClassFromString(@"NSEvent"), NSSelectorFromString(@"removeMonitor:"), monitor);
    }
}
#endif

#pragma mark Input

static const void *NSCCatalystInputKey = &NSCCatalystInputKey;

@interface NSCCatalystInput () <UIGestureRecognizerDelegate>
@end

@implementation NSCCatalystInput {
    __weak UIView *_view;
    NSCCatalystHandler _handler;
    NSUInteger _kinds;
    NSUInteger _dragKeys;
    BOOL _consumeSecondary;
    UIPanGestureRecognizer *_modifierPan;
    UIPanGestureRecognizer *_wheel;
    UIPanGestureRecognizer *_scroll;
    UIPinchGestureRecognizer *_pinch;
    UIRotationGestureRecognizer *_rotation;
    UITapGestureRecognizer *_click;
    UITapGestureRecognizer *_doubleClick;
    UIHoverGestureRecognizer *_hover;
    CGPoint _scrollAnchor;
    CGFloat _lastPinchScale;
    CGFloat _lastRotation;
    BOOL _coasting;
    BOOL _tracking;
    id _secondaryMonitor;
    id _scrollMonitor;
    id _flagsMonitor;
}

+ (instancetype)startForView:(UIView *)view kinds:(NSUInteger)kinds dragKeys:(NSUInteger)dragKeys consumeSecondary:(BOOL)consumeSecondary handler:(NSCCatalystHandler)handler {
#if TARGET_OS_MACCATALYST
    if (!view || !handler) {
        return nil;
    }
    NSCCatalystInput *previous = objc_getAssociatedObject(view, NSCCatalystInputKey);
    [previous stop];
    NSCCatalystInput *instance = [NSCCatalystInput new];
    instance->_view = view;
    instance->_handler = [handler copy];
    instance->_dragKeys = dragKeys & NSCCatalystModifierMask;
    instance->_consumeSecondary = consumeSecondary;
    objc_setAssociatedObject(view, NSCCatalystInputKey, instance, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [instance setKinds:kinds];
    return instance;
#else
    return nil;
#endif
}

+ (NSUInteger)currentModifiers {
#if TARGET_OS_MACCATALYST
    Class eventClass = NSClassFromString(@"NSEvent");
    SEL selector = NSSelectorFromString(@"modifierFlags");
    if (eventClass && [eventClass respondsToSelector:selector]) {
        return ((NSUInteger (*)(id, SEL))objc_msgSend)(eventClass, selector) & NSCCatalystModifierMask;
    }
#endif
    return 0;
}

#if TARGET_OS_MACCATALYST
- (void)emit:(NSCCatalystEvent *)event {
    NSCCatalystHandler handler = _handler;
    if (handler) {
        handler(event);
    }
}

- (NSCCatalystEvent *)eventOfKind:(NSCCatalystKind)kind phase:(NSCCatalystPhase)phase location:(CGPoint)location modifiers:(NSUInteger)modifiers {
    NSCCatalystEvent *event = [NSCCatalystEvent new];
    event.kind = kind;
    event.phase = phase;
    event.location = location;
    event.modifiers = modifiers & NSCCatalystModifierMask;
    return event;
}

#pragma mark install and remove

- (void)install:(UIGestureRecognizer *)recognizer {
    recognizer.delegate = self;
    [_view addGestureRecognizer:recognizer];
}

- (void)uninstall:(UIGestureRecognizer *)recognizer {
    if (recognizer) {
        recognizer.delegate = nil;
        [recognizer.view removeGestureRecognizer:recognizer];
    }
}

// the recognizer of a kind exists exactly while the kind is wanted
- (id)recognizer:(UIGestureRecognizer *)current wanted:(BOOL)wanted make:(UIGestureRecognizer * (^)(void))make {
    if (wanted && !current) {
        UIGestureRecognizer *recognizer = make();
        [self install:recognizer];
        return recognizer;
    }
    if (!wanted && current) {
        [self uninstall:current];
        return nil;
    }
    return current;
}

- (id)monitor:(id)current wanted:(BOOL)wanted mask:(unsigned long long)mask handler:(id (^)(id event))handler {
    if (wanted && !current) {
        return NSCAddMonitor(mask, handler);
    }
    if (!wanted && current) {
        NSCRemoveMonitor(current);
        return nil;
    }
    return current;
}

- (UITapGestureRecognizer *)tapWithTaps:(NSUInteger)taps action:(SEL)action {
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:action];
    tap.numberOfTapsRequired = taps;
    // the mouse is an indirect pointer; a click of any other touch type is welcome too
    tap.allowedTouchTypes = @[ @(UITouchTypeDirect), @(UITouchTypeIndirect), @(UITouchTypeIndirectPointer), @(UITouchTypePencil) ];
    tap.buttonMaskRequired = UIEventButtonMaskPrimary;
    // the view's own recognizers keep getting their touches, and on time (a double click would otherwise hold back the touch end of the first click)
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    return tap;
}

- (void)setKinds:(NSUInteger)kinds {
    // after `stop` (no handler) nothing is installed again
    if (!_view || !_handler) {
        return;
    }
    _kinds = kinds;
    __weak NSCCatalystInput *weakSelf = self;
    BOOL scroll = (kinds & NSCKindBit(NSCCatalystKindScroll)) != 0;
    BOOL secondary = (kinds & (NSCKindBit(NSCCatalystKindSecondaryDown) | NSCKindBit(NSCCatalystKindSecondaryDragged) | NSCKindBit(NSCCatalystKindSecondaryUp))) != 0;

    // a mouse wheel notch (discrete) and a two-finger trackpad scroll (continuous) are scroll events, never touches
    _wheel = [self recognizer:_wheel wanted:scroll make:^UIGestureRecognizer * {
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onWheel:)];
        pan.allowedScrollTypesMask = UIScrollTypeMaskDiscrete;
        return pan;
    }];
    _scroll = [self recognizer:_scroll wanted:scroll make:^UIGestureRecognizer * {
        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onScroll:)];
        pan.allowedScrollTypesMask = UIScrollTypeMaskContinuous;
        return pan;
    }];
    // a trackpad pinch and rotation never reach the view as touches on Mac
    _pinch = [self recognizer:_pinch wanted:(kinds & NSCKindBit(NSCCatalystKindPinch)) != 0 make:^UIGestureRecognizer * {
        UIPinchGestureRecognizer *pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(onPinch:)];
        pinch.cancelsTouchesInView = NO;
        return pinch;
    }];
    _rotation = [self recognizer:_rotation wanted:(kinds & NSCKindBit(NSCCatalystKindRotate)) != 0 make:^UIGestureRecognizer * {
        UIRotationGestureRecognizer *rotation = [[UIRotationGestureRecognizer alloc] initWithTarget:self action:@selector(onRotate:)];
        rotation.cancelsTouchesInView = NO;
        return rotation;
    }];
    _click = [self recognizer:_click wanted:(kinds & NSCKindBit(NSCCatalystKindClick)) != 0 make:^UIGestureRecognizer * {
        return [self tapWithTaps:1 action:@selector(onClick:)];
    }];
    _doubleClick = [self recognizer:_doubleClick wanted:(kinds & NSCKindBit(NSCCatalystKindDoubleClick)) != 0 make:^UIGestureRecognizer * {
        return [self tapWithTaps:2 action:@selector(onDoubleClick:)];
    }];
    // a drag with the drag keys held: a drag without them stays the view's own pan
    _modifierPan = [self recognizer:_modifierPan wanted:(kinds & NSCKindBit(NSCCatalystKindModifierDrag)) != 0 && _dragKeys != 0 make:^UIGestureRecognizer * {
        return [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onModifierPan:)];
    }];
    _hover = [self recognizer:_hover wanted:(kinds & NSCKindBit(NSCCatalystKindHover)) != 0 make:^UIGestureRecognizer * {
        return [[UIHoverGestureRecognizer alloc] initWithTarget:self action:@selector(onHover:)];
    }];

    _secondaryMonitor = [self monitor:_secondaryMonitor wanted:secondary mask:NSCEventMaskRightMouseDown | NSCEventMaskRightMouseUp | NSCEventMaskRightMouseDragged handler:^id(id event) {
        // nil would consume the event: without the input (gone with its view) the event goes on
        NSCCatalystInput *strongSelf = weakSelf;
        return strongSelf ? [strongSelf onSecondaryMouseEvent:event] : event;
    }];
    // the scroll events are only looked at, for the coasting of a trackpad scroll: UIKit does not tell it
    _scrollMonitor = [self monitor:_scrollMonitor wanted:scroll mask:NSCEventMaskScrollWheel handler:^id(id event) {
        [weakSelf noteScrollEvent:event];
        return event;
    }];
    _flagsMonitor = [self monitor:_flagsMonitor wanted:(kinds & NSCKindBit(NSCCatalystKindModifiersChanged)) != 0 mask:NSCEventMaskFlagsChanged handler:^id(id event) {
        [weakSelf noteFlagsEvent:event];
        return event;
    }];
    if (!scroll) {
        _coasting = NO;
    }
}

#pragma mark AppKit events

- (void)noteScrollEvent:(id)event {
    SEL selector = NSSelectorFromString(@"momentumPhase");
    if ([event respondsToSelector:selector]) {
        _coasting = (((NSUInteger (*)(id, SEL))objc_msgSend)(event, selector) & NSCEventPhaseCoasting) != 0;
    }
}

- (void)noteFlagsEvent:(id)event {
    NSCCatalystEvent *modifiers = [self eventOfKind:NSCCatalystKindModifiersChanged phase:NSCCatalystPhaseChanged location:CGPointZero modifiers:NSCEventModifiers(event)];
    [self emit:modifiers];
}

// the secondary button: nil consumes the event, the event itself lets UIKit have it
- (id)onSecondaryMouseEvent:(id)event {
    UIView *view = _view;
    UIWindow *window = view.window;
    if (!view) {
        // the view is gone without a stop: let go of the monitors
        [self stop];
        return event;
    }
    CGPoint windowPoint;
    if (!window || !_handler || !NSCUIKitWindowPoint(event, window, &windowPoint)) {
        return event;
    }
    NSUInteger type = ((NSUInteger (*)(id, SEL))objc_msgSend)(event, NSSelectorFromString(@"type"));
    if (type == NSCEventTypeRightMouseDown) {
        // only presses on the view itself (or what it holds), not on what is drawn over it
        UIView *hit = [window hitTest:windowPoint withEvent:nil];
        if (hit != view && ![hit isDescendantOfView:view]) {
            return event;
        }
        _tracking = YES;
    } else if (!_tracking) {
        return event;
    }
    if (type == NSCEventTypeRightMouseUp) {
        _tracking = NO;
    }
    NSCCatalystKind kind = type == NSCEventTypeRightMouseDown ? NSCCatalystKindSecondaryDown : (type == NSCEventTypeRightMouseUp ? NSCCatalystKindSecondaryUp : NSCCatalystKindSecondaryDragged);
    NSCCatalystPhase phase = kind == NSCCatalystKindSecondaryDown ? NSCCatalystPhaseBegan : (kind == NSCCatalystKindSecondaryUp ? NSCCatalystPhaseEnded : NSCCatalystPhaseChanged);
    if (_kinds & NSCKindBit(kind)) {
        [self emit:[self eventOfKind:kind phase:phase location:[view convertPoint:windowPoint fromView:nil] modifiers:NSCEventModifiers(event)]];
    }
    return _consumeSecondary ? nil : event;
}

#pragma mark recognizers

- (void)onModifierPan:(UIPanGestureRecognizer *)recognizer {
    [self emit:[self eventOfKind:NSCCatalystKindModifierDrag phase:NSCPhaseOfState(recognizer.state) location:[recognizer locationInView:recognizer.view] modifiers:recognizer.modifierFlags]];
}

// the translation since the last event; a scroll pan's location moves with its translation, so the cursor is where it began
- (void)onScrollRecognizer:(UIPanGestureRecognizer *)recognizer precise:(BOOL)precise {
    if (recognizer.state == UIGestureRecognizerStateBegan) {
        _scrollAnchor = [recognizer locationInView:recognizer.view];
    }
    CGPoint translation = [recognizer translationInView:recognizer.view];
    [recognizer setTranslation:CGPointZero inView:recognizer.view];
    NSCCatalystPhase phase = NSCPhaseOfState(recognizer.state);
    BOOL moved = translation.x != 0 || translation.y != 0;
    // the translation of the first event is dropped, as the recognizer reports it with the move that made it begin
    if (phase == NSCCatalystPhaseChanged && !moved) {
        return;
    }
    NSCCatalystEvent *event = [self eventOfKind:NSCCatalystKindScroll phase:phase location:_scrollAnchor modifiers:recognizer.modifierFlags];
    event.precise = precise;
    event.inertia = precise && _coasting;
    if (phase == NSCCatalystPhaseChanged) {
        event.deltaX = translation.x;
        event.deltaY = translation.y;
    }
    [self emit:event];
}

- (void)onWheel:(UIPanGestureRecognizer *)recognizer {
    [self onScrollRecognizer:recognizer precise:NO];
}

- (void)onScroll:(UIPanGestureRecognizer *)recognizer {
    [self onScrollRecognizer:recognizer precise:YES];
}

- (void)onPinch:(UIPinchGestureRecognizer *)recognizer {
    NSCCatalystPhase phase = NSCPhaseOfState(recognizer.state);
    if (phase == NSCCatalystPhaseBegan) {
        _lastPinchScale = 1;
    }
    NSCCatalystEvent *event = [self eventOfKind:NSCCatalystKindPinch phase:phase location:[recognizer locationInView:recognizer.view] modifiers:recognizer.modifierFlags];
    if (phase != NSCCatalystPhaseBegan) {
        event.scale = recognizer.scale;
        event.scaleDelta = phase == NSCCatalystPhaseChanged && _lastPinchScale > 0 ? recognizer.scale / _lastPinchScale : 1;
        _lastPinchScale = recognizer.scale;
    }
    [self emit:event];
}

- (void)onRotate:(UIRotationGestureRecognizer *)recognizer {
    NSCCatalystPhase phase = NSCPhaseOfState(recognizer.state);
    if (phase == NSCCatalystPhaseBegan) {
        _lastRotation = 0;
    }
    NSCCatalystEvent *event = [self eventOfKind:NSCCatalystKindRotate phase:phase location:[recognizer locationInView:recognizer.view] modifiers:recognizer.modifierFlags];
    if (phase != NSCCatalystPhaseBegan) {
        event.rotation = recognizer.rotation;
        event.rotationDelta = phase == NSCCatalystPhaseChanged ? recognizer.rotation - _lastRotation : 0;
        _lastRotation = recognizer.rotation;
    }
    [self emit:event];
}

- (void)onClick:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state == UIGestureRecognizerStateEnded) {
        NSCCatalystEvent *event = [self eventOfKind:NSCCatalystKindClick phase:NSCCatalystPhaseEnded location:[recognizer locationInView:recognizer.view] modifiers:recognizer.modifierFlags];
        event.clickCount = 1;
        [self emit:event];
    }
}

- (void)onDoubleClick:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state == UIGestureRecognizerStateEnded) {
        NSCCatalystEvent *event = [self eventOfKind:NSCCatalystKindDoubleClick phase:NSCCatalystPhaseEnded location:[recognizer locationInView:recognizer.view] modifiers:recognizer.modifierFlags];
        event.clickCount = 2;
        [self emit:event];
    }
}

- (void)onHover:(UIHoverGestureRecognizer *)recognizer {
    [self emit:[self eventOfKind:NSCCatalystKindHover phase:NSCPhaseOfState(recognizer.state) location:[recognizer locationInView:recognizer.view] modifiers:recognizer.modifierFlags]];
}

#pragma mark UIGestureRecognizerDelegate

// the drag keys must be held for the modifier drag
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveEvent:(UIEvent *)event {
    return recognizer != _modifierPan || (_dragKeys != 0 && (event.modifierFlags & _dragKeys) == _dragKeys);
}

// scroll events only: a left-drag stays the view's own pan
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    return recognizer != _wheel && recognizer != _scroll;
}

// a trackpad pinch usually turns a little too; clicks and the hover only watch, the view's own recognizers go on
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    if (recognizer == _click || recognizer == _doubleClick || recognizer == _hover) {
        return YES;
    }
    return (recognizer == _pinch && other == _rotation) || (recognizer == _rotation && other == _pinch);
}
#else
- (void)setKinds:(NSUInteger)kinds {
}
#endif

#if TARGET_OS_MACCATALYST
// the view went away without a `stop`: the event monitors are the app's, they do not go with it
- (void)dealloc {
    NSCRemoveMonitor(_secondaryMonitor);
    NSCRemoveMonitor(_scrollMonitor);
    NSCRemoveMonitor(_flagsMonitor);
}
#endif

- (void)stop {
#if TARGET_OS_MACCATALYST
    UIView *view = _view;
    for (UIGestureRecognizer *recognizer in @[ _modifierPan ?: [NSNull null], _wheel ?: [NSNull null], _scroll ?: [NSNull null], _pinch ?: [NSNull null], _rotation ?: [NSNull null], _click ?: [NSNull null], _doubleClick ?: [NSNull null], _hover ?: [NSNull null] ]) {
        if ([recognizer isKindOfClass:[UIGestureRecognizer class]]) {
            [self uninstall:recognizer];
        }
    }
    _modifierPan = nil;
    _wheel = nil;
    _scroll = nil;
    _pinch = nil;
    _rotation = nil;
    _click = nil;
    _doubleClick = nil;
    _hover = nil;
    NSCRemoveMonitor(_secondaryMonitor);
    NSCRemoveMonitor(_scrollMonitor);
    NSCRemoveMonitor(_flagsMonitor);
    _secondaryMonitor = nil;
    _scrollMonitor = nil;
    _flagsMonitor = nil;
    _handler = nil;
    _kinds = 0;
    _tracking = NO;
    _coasting = NO;
    if (view && objc_getAssociatedObject(view, NSCCatalystInputKey) == self) {
        objc_setAssociatedObject(view, NSCCatalystInputKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
#endif
}

@end

#pragma mark Window

static BOOL NSCFinite(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) && isfinite(rect.size.width) && isfinite(rect.size.height);
}

#if TARGET_OS_MACCATALYST
// CGFLOAT_MAX makes UIKit trip over its own arithmetic, so no maximum is a very large one
static const CGFloat NSCNoMaximumSide = 10000000;

static UIWindowScene *NSCPrimaryScene(void) {
    UIWindowScene *first = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) {
            if (scene.activationState == UISceneActivationStateForegroundActive) {
                return (UIWindowScene *)scene;
            }
            first = first ?: (UIWindowScene *)scene;
        }
    }
    return first;
}

static CGRect NSCSceneFrame(UIWindowScene *scene) {
    if (scene) {
        if (@available(macCatalyst 16.0, *)) {
            return scene.effectiveGeometry.systemFrame;
        }
    }
    return CGRectNull;
}

// the visible frames of the screens (the menu bar and the dock left out), in the system's frame: the origin at the top-left of the main display
static NSArray<NSValue *> *NSCScreenFrames(void) {
    Class screenClass = NSClassFromString(@"NSScreen");
    if (!screenClass) {
        return @[];
    }
    NSArray *screens = ((id (*)(id, SEL))objc_msgSend)(screenClass, NSSelectorFromString(@"screens"));
    CGRect primary;
    if (screens.count == 0 || !NSCStructForKey(screens.firstObject, @"frame", &primary, sizeof(primary))) {
        return @[];
    }
    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    for (id screen in screens) {
        CGRect visible;
        if (NSCStructForKey(screen, @"visibleFrame", &visible, sizeof(visible)) && visible.size.width > 0 && visible.size.height > 0) {
            visible.origin.y = primary.size.height - (visible.origin.y + visible.size.height);
            [frames addObject:[NSValue valueWithCGRect:visible]];
        }
    }
    return frames;
}

// a window seen by the KVO of the scene's geometry
@interface NSCCatalystFrameObserver : NSObject
- (instancetype)initWithScene:(UIWindowScene *)scene handler:(void (^)(CGRect))handler;
- (void)invalidate;
@end

@implementation NSCCatalystFrameObserver {
    __weak UIWindowScene *_scene;
    void (^_handler)(CGRect);
}

- (instancetype)initWithScene:(UIWindowScene *)scene handler:(void (^)(CGRect))handler {
    if ((self = [super init])) {
        _scene = scene;
        _handler = [handler copy];
        [scene addObserver:self forKeyPath:@"effectiveGeometry" options:NSKeyValueObservingOptionNew context:NULL];
    }
    return self;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    void (^handler)(CGRect) = _handler;
    UIWindowScene *scene = _scene;
    if (handler && scene) {
        handler(NSCSceneFrame(scene));
    }
}

- (void)invalidate {
    UIWindowScene *scene = _scene;
    _scene = nil;
    _handler = nil;
    if (scene) {
        @try {
            [scene removeObserver:self forKeyPath:@"effectiveGeometry"];
        } @catch (NSException *exception) {
        }
    }
}

- (void)dealloc {
    [self invalidate];
}
@end
#endif

@implementation NSCCatalystWindow

+ (CGRect)frame {
#if TARGET_OS_MACCATALYST
    return NSCSceneFrame(NSCPrimaryScene());
#else
    return CGRectNull;
#endif
}

+ (BOOL)setFrame:(CGRect)frame {
#if TARGET_OS_MACCATALYST
    UIWindowScene *scene = NSCPrimaryScene();
    if (!scene || !NSCFinite(frame)) {
        return NO;
    }
    if (@available(macCatalyst 16.0, *)) {
        UIWindowSceneGeometryPreferencesMac *preferences = [[UIWindowSceneGeometryPreferencesMac alloc] initWithSystemFrame:frame];
        [scene requestGeometryUpdateWithPreferences:preferences
                                       errorHandler:^(NSError *error) {
                                           NSLog(@"ui-catalyst: the window frame was refused: %@", error.localizedDescription);
                                       }];
        return YES;
    }
    return NO;
#else
    return NO;
#endif
}

+ (BOOL)setMinimumSize:(CGSize)minimum maximumSize:(CGSize)maximum {
#if TARGET_OS_MACCATALYST
    // sizeRestrictions is nil everywhere but Mac Catalyst
    UISceneSizeRestrictions *restrictions = NSCPrimaryScene().sizeRestrictions;
    if (!restrictions) {
        return NO;
    }
    restrictions.minimumSize = minimum;
    restrictions.maximumSize = CGSizeMake(maximum.width > 0 ? maximum.width : NSCNoMaximumSide, maximum.height > 0 ? maximum.height : NSCNoMaximumSide);
    return YES;
#else
    return NO;
#endif
}

+ (CGRect)constrainedFrame:(CGRect)frame minimumSize:(CGSize)minimum maximumSize:(CGSize)maximum {
    if (!NSCFinite(frame) || frame.size.width <= 0 || frame.size.height <= 0) {
        return CGRectNull;
    }
#if TARGET_OS_MACCATALYST
    NSArray<NSValue *> *screens = NSCScreenFrames();
    CGFloat width = frame.size.width;
    CGFloat height = frame.size.height;
    // the size: within the screens, then within the limits (the minimum wins)
    CGFloat largestWidth = 0;
    CGFloat largestHeight = 0;
    for (NSValue *value in screens) {
        largestWidth = MAX(largestWidth, value.CGRectValue.size.width);
        largestHeight = MAX(largestHeight, value.CGRectValue.size.height);
    }
    if (largestWidth > 0) {
        width = MIN(width, largestWidth);
        height = MIN(height, largestHeight);
    }
    if (maximum.width > 0) {
        width = MIN(width, maximum.width);
    }
    if (maximum.height > 0) {
        height = MIN(height, maximum.height);
    }
    width = MAX(width, minimum.width);
    height = MAX(height, minimum.height);
    CGRect result = CGRectMake(frame.origin.x, frame.origin.y, width, height);
    if (screens.count == 0) {
        return result;
    }

    // the position: on the screen it overlaps most, else on the nearest one
    CGRect best = screens.firstObject.CGRectValue;
    CGFloat bestArea = -1;
    CGFloat bestDistance = CGFLOAT_MAX;
    CGPoint center = CGPointMake(CGRectGetMidX(result), CGRectGetMidY(result));
    for (NSValue *value in screens) {
        CGRect screen = value.CGRectValue;
        CGRect overlap = CGRectIntersection(result, screen);
        CGFloat area = CGRectIsNull(overlap) ? 0 : overlap.size.width * overlap.size.height;
        CGFloat distance = hypot(center.x - CGRectGetMidX(screen), center.y - CGRectGetMidY(screen));
        if (area > bestArea || (area == bestArea && distance < bestDistance)) {
            best = screen;
            bestArea = area;
            bestDistance = distance;
        }
    }
    CGRect overlap = CGRectIntersection(result, best);
    // reachable: enough of it is on the screen to grab it, and its title bar is not above the menu bar
    BOOL reachable = !CGRectIsNull(overlap) && overlap.size.width >= MIN(width, 160) && overlap.size.height >= MIN(height, 120) && result.origin.y >= best.origin.y - 1;
    if (!reachable) {
        result.origin.x = MAX(best.origin.x, MIN(result.origin.x, CGRectGetMaxX(best) - width));
        result.origin.y = MAX(best.origin.y, MIN(result.origin.y, CGRectGetMaxY(best) - height));
    }
    return result;
#else
    return frame;
#endif
}

+ (id)observeFrame:(void (^)(CGRect))handler {
#if TARGET_OS_MACCATALYST
    UIWindowScene *scene = NSCPrimaryScene();
    if (!scene || !handler) {
        return nil;
    }
    return [[NSCCatalystFrameObserver alloc] initWithScene:scene handler:handler];
#else
    return nil;
#endif
}

+ (void)stopObserving:(id)token {
#if TARGET_OS_MACCATALYST
    if ([token isKindOfClass:[NSCCatalystFrameObserver class]]) {
        [(NSCCatalystFrameObserver *)token invalidate];
    }
#endif
}

@end
