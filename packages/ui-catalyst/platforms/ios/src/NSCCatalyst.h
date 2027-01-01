#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/** What an `NSCCatalystEvent` is about. The raw values are the bit positions of the `kinds` mask. */
typedef NS_ENUM(NSInteger, NSCCatalystKind) {
    /** A mouse wheel notch (`precise` NO) or a trackpad two-finger scroll (`precise` YES, `inertia` YES while the fingers are up and it coasts). */
    NSCCatalystKindScroll = 0,
    /** A trackpad pinch: `scale` since it began, `scaleDelta` since the last event, `location` its centre. */
    NSCCatalystKindPinch = 1,
    /** A trackpad rotation: `rotation` since it began, `rotationDelta` since the last event, radians, clockwise positive. */
    NSCCatalystKindRotate = 2,
    /** A primary button click (phase Ended). */
    NSCCatalystKindClick = 3,
    /** The second click of a double click (phase Ended); the first one was a Click too. */
    NSCCatalystKindDoubleClick = 4,
    /** The secondary (right) button went down, moved with the button down, went up. Only the presses landing on the view are reported. */
    NSCCatalystKindSecondaryDown = 5,
    NSCCatalystKindSecondaryDragged = 6,
    NSCCatalystKindSecondaryUp = 7,
    /** A primary button drag while the drag modifier keys are held (phases Began, Changed, Ended). A drag without them stays the view's own. */
    NSCCatalystKindModifierDrag = 8,
    /** The cursor over the view: Began when it enters, Changed when it moves, Ended when it leaves. */
    NSCCatalystKindHover = 9,
    /** The modifier keys changed (`modifiers`). Not tied to the view: it is the keyboard state of the app. */
    NSCCatalystKindModifiersChanged = 10
};

typedef NS_ENUM(NSInteger, NSCCatalystPhase) {
    NSCCatalystPhaseBegan = 0,
    NSCCatalystPhaseChanged = 1,
    NSCCatalystPhaseEnded = 2
};

/** One input event. The fields a kind does not use are 0 (`scale` and `scaleDelta` 1). */
@interface NSCCatalystEvent : NSObject
@property (nonatomic, readonly) NSCCatalystKind kind;
@property (nonatomic, readonly) NSCCatalystPhase phase;
/** In the view's coordinates, in points. */
@property (nonatomic, readonly) CGPoint location;
/** Scroll: the translation since the last event, as UIKit reports it (points). */
@property (nonatomic, readonly) CGFloat deltaX;
@property (nonatomic, readonly) CGFloat deltaY;
@property (nonatomic, readonly) CGFloat scale;
@property (nonatomic, readonly) CGFloat scaleDelta;
@property (nonatomic, readonly) CGFloat rotation;
@property (nonatomic, readonly) CGFloat rotationDelta;
/** Scroll: a trackpad (YES) or a mouse wheel notch (NO). */
@property (nonatomic, readonly) BOOL precise;
/** Scroll: the trackpad is coasting after the fingers left it. */
@property (nonatomic, readonly) BOOL inertia;
/** `UIKeyModifierFlags` held: alphaShift 1<<16, shift 1<<17, control 1<<18, alternate 1<<19, command 1<<20. */
@property (nonatomic, readonly) NSUInteger modifiers;
/** Click: 1, DoubleClick: 2. */
@property (nonatomic, readonly) NSInteger clickCount;
@end

typedef void (^NSCCatalystHandler)(NSCCatalystEvent *event);

/**
 * Mouse and trackpad input over a view, on Mac Catalyst, as plain events for the handler; what they mean is the caller's.
 * Only the kinds asked for are installed (a gesture recognizer of the view, or an AppKit event monitor), so a kind nobody listens to costs nothing.
 * UIKit gives no right-button drags to gesture recognizers (a right-click is a context menu request on mouse down), so the secondary button is read
 * from AppKit's events, and the presses landing on the view are consumed (unless `consumeSecondary` is NO). Elsewhere than Mac Catalyst, `startForView` answers nil.
 */
@interface NSCCatalystInput : NSObject
/**
 * The instance lives until `stop` (the view keeps it, a second start on the same view replaces the first).
 * `kinds` is a bit mask of `1 << NSCCatalystKind`. `dragKeys` are the `UIKeyModifierFlags` that must all be held for a ModifierDrag (0 switches it off).
 */
+ (nullable instancetype)startForView:(UIView *)view kinds:(NSUInteger)kinds dragKeys:(NSUInteger)dragKeys consumeSecondary:(BOOL)consumeSecondary handler:(NSCCatalystHandler)handler;
/** Changes the kinds reported: the recognizers and monitors of a kind are installed or removed. */
- (void)setKinds:(NSUInteger)kinds;
- (void)stop;
/** The modifier keys held now (`UIKeyModifierFlags`), 0 outside Mac Catalyst. */
+ (NSUInteger)currentModifiers;
@end

/**
 * The window of a Mac Catalyst app (the first window scene), in the system's frame: points, the origin (0, 0) at the top-left of the main display.
 * Everything answers as "no window" (CGRectNull, NO) outside Mac Catalyst.
 */
@interface NSCCatalystWindow : NSObject
/** The window frame, CGRectNull when there is none. */
+ (CGRect)frame;
/** Asks the system to move and resize the window; NO when there is no window or the system has no such call. */
+ (BOOL)setFrame:(CGRect)frame;
/** The size the user (and `setFrame`) can give the window. A zero width or height in `maximum` is no maximum. */
+ (BOOL)setMinimumSize:(CGSize)minimum maximumSize:(CGSize)maximum;
/**
 * `frame` made safe to restore: its size within `minimum` and `maximum` (zero is no limit) and within the largest screen, and where at least a part of it
 * (its title bar included) can be reached on a screen; else moved onto the nearest screen. CGRectNull when `frame` is not a finite rectangle.
 */
+ (CGRect)constrainedFrame:(CGRect)frame minimumSize:(CGSize)minimum maximumSize:(CGSize)maximum;
/** Calls `handler` with the new frame each time the window moves or is resized (the window's own, many calls while dragging). Keep the token, `stopObserving` it. */
+ (nullable id)observeFrame:(void (^)(CGRect frame))handler;
+ (void)stopObserving:(nullable id)token;
@end

NS_ASSUME_NONNULL_END
