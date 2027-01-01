#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * The app as a whole on Mac Catalyst: its window being hidden instead of closed, its Dock icon, quitting.
 * AppKit is loaded in a Catalyst app but its headers are not available, so everything goes through the runtime.
 * Everything does nothing elsewhere than Mac Catalyst.
 */
@interface NSCCatalystApp : NSObject
/**
 * The close button of the window and ⌘W hide the window instead of closing it, and the app leaves the Dock while the window is hidden (the app goes on running,
 * what plays keeps playing). `showWindow`, or the activation of the app (a launch from Finder or Spotlight), brings both back.
 */
+ (void)setCloseHidesWindow:(BOOL)hides;
+ (BOOL)closeHidesWindow;
/** Shows the window, back in the Dock, and activates the app. */
+ (void)showWindow;
/** Hides the window and takes the app out of the Dock. */
+ (void)hideWindow;
+ (BOOL)windowHidden;
+ (void)quit;
@end

/**
 * An item of the menu bar with a menu. An item of `items` is a dictionary: `id` (handed to the handler), `title`, and optionally `enabled` (default YES),
 * `checked` (default NO), `separator` (YES: a line, the rest is ignored).
 */
@interface NSCCatalystStatusItem : NSObject
/** nil elsewhere than Mac Catalyst. `symbol` is the name of an SF Symbol, drawn as a template image of the menu bar. */
+ (nullable instancetype)createWithSymbol:(NSString *)symbol tooltip:(nullable NSString *)tooltip items:(NSArray<NSDictionary<NSString *, id> *> *)items handler:(void (^)(NSString *identifier))handler;
- (void)setItems:(NSArray<NSDictionary<NSString *, id> *> *)items;
- (void)remove;
@end

NS_ASSUME_NONNULL_END
