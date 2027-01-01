#import "NSCCatalystApp.h"
#import <objc/message.h>
#import <objc/runtime.h>

#if TARGET_OS_MACCATALYST
typedef id (*NSCSendId)(id, SEL);
typedef void (*NSCSendObject)(id, SEL, id);
typedef void (*NSCSendBool)(id, SEL, BOOL);
typedef BOOL (*NSCSendReturnBool)(id, SEL);

static const NSInteger NSCActivationPolicyRegular = 0;
static const NSInteger NSCActivationPolicyAccessory = 1;
static const CGFloat NSCVariableStatusItemLength = -1;

static id NSCSharedApplication(void) {
    return ((NSCSendId)objc_msgSend)(NSClassFromString(@"NSApplication"), NSSelectorFromString(@"sharedApplication"));
}

static __weak id NSCKnownWindow;

/** The window of the UIKit scene: the one AppKit lets become main. A hidden window cannot become main (it must be visible), so the one found before is kept. */
static id NSCMainWindow(void) {
    for (id window in ((NSCSendId)objc_msgSend)(NSCSharedApplication(), NSSelectorFromString(@"windows"))) {
        if (((NSCSendReturnBool)objc_msgSend)(window, NSSelectorFromString(@"canBecomeMainWindow"))) {
            NSCKnownWindow = window;
            return window;
        }
    }
    return NSCKnownWindow;
}

static void NSCSetActivationPolicy(NSInteger policy) {
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(NSCSharedApplication(), NSSelectorFromString(@"setActivationPolicy:"), policy);
}

static BOOL NSCHidesOnClose = NO;
static BOOL NSCCloseHooked = NO;
static BOOL NSCObserving = NO;

/** Puts the hook on the window delegate once the window has one: the window does not exist yet when the app asks, so each notification that tells of a window tries again. */
static void NSCHookClose(void) {
    if (NSCCloseHooked) {
        return;
    }
    id window = NSCMainWindow();
    id delegate = window ? ((NSCSendId)objc_msgSend)(window, NSSelectorFromString(@"delegate")) : nil;
    if (!delegate) {
        return;
    }
    NSCCloseHooked = YES;
    // performClose (the red button, ⌘W) asks the delegate of the window first: answering NO and hiding the window is what keeps the scene alive
    SEL selector = NSSelectorFromString(@"windowShouldClose:");
    Class delegateClass = object_getClass(delegate);
    BOOL responds = class_respondsToSelector(delegateClass, selector);
    IMP original = responds ? class_getMethodImplementation(delegateClass, selector) : NULL;
    BOOL (^replacement)(id, id) = ^BOOL(id receiver, id sender) {
        if (NSCHidesOnClose) {
            [NSCCatalystApp hideWindow];
            return NO;
        }
        return original ? ((BOOL (*)(id, SEL, id))original)(receiver, selector, sender) : YES;
    };
    class_replaceMethod(delegateClass, selector, imp_implementationWithBlock(replacement), "B@:@");
}

static void NSCObserve(void) {
    if (NSCObserving) {
        return;
    }
    NSCObserving = YES;
    void (^onChange)(NSNotification *) = ^(NSNotification *note) {
        NSCHookClose();
    };
    [[NSNotificationCenter defaultCenter] addObserverForName:@"NSWindowDidBecomeMainNotification" object:nil queue:nil usingBlock:onChange];
    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        NSCHookClose();
        // a launch (Finder, Spotlight) while the window is hidden brings it back
        if (NSCHidesOnClose && [NSCCatalystApp windowHidden]) {
            [NSCCatalystApp showWindow];
        }
    }];
}

@interface NSCCatalystStatusTarget : NSObject
@property(nonatomic, copy) void (^handler)(NSString *identifier);
- (void)itemChosen:(id)sender;
@end

@implementation NSCCatalystStatusTarget
- (void)itemChosen:(id)sender {
    NSString *identifier = ((NSCSendId)objc_msgSend)(sender, NSSelectorFromString(@"representedObject"));
    if (identifier) {
        self.handler(identifier);
    }
}
@end
#endif

@implementation NSCCatalystApp

+ (void)setCloseHidesWindow:(BOOL)hides {
#if TARGET_OS_MACCATALYST
    NSCHidesOnClose = hides;
    if (hides) {
        NSCObserve();
        NSCHookClose();
    } else if ([self windowHidden]) {
        [self showWindow];
    }
#endif
}

+ (BOOL)closeHidesWindow {
#if TARGET_OS_MACCATALYST
    return NSCHidesOnClose;
#else
    return NO;
#endif
}

+ (void)showWindow {
#if TARGET_OS_MACCATALYST
    NSCSetActivationPolicy(NSCActivationPolicyRegular);
    id window = NSCMainWindow();
    if (window) {
        ((NSCSendObject)objc_msgSend)(window, NSSelectorFromString(@"makeKeyAndOrderFront:"), nil);
    }
    ((NSCSendBool)objc_msgSend)(NSCSharedApplication(), NSSelectorFromString(@"activateIgnoringOtherApps:"), YES);
#endif
}

+ (void)hideWindow {
#if TARGET_OS_MACCATALYST
    id window = NSCMainWindow();
    if (!window) {
        return;
    }
    ((NSCSendObject)objc_msgSend)(window, NSSelectorFromString(@"orderOut:"), nil);
    NSCSetActivationPolicy(NSCActivationPolicyAccessory);
#endif
}

+ (BOOL)windowHidden {
#if TARGET_OS_MACCATALYST
    id window = NSCMainWindow();
    return window && !((NSCSendReturnBool)objc_msgSend)(window, NSSelectorFromString(@"isVisible"));
#else
    return NO;
#endif
}

+ (void)quit {
#if TARGET_OS_MACCATALYST
    ((NSCSendObject)objc_msgSend)(NSCSharedApplication(), NSSelectorFromString(@"terminate:"), nil);
#endif
}

@end

@implementation NSCCatalystStatusItem {
#if TARGET_OS_MACCATALYST
    id _statusItem;
    NSCCatalystStatusTarget *_target;
#endif
}

+ (nullable instancetype)createWithSymbol:(NSString *)symbol tooltip:(nullable NSString *)tooltip items:(NSArray<NSDictionary<NSString *, id> *> *)items handler:(void (^)(NSString *))handler {
#if TARGET_OS_MACCATALYST
    NSCCatalystStatusItem *instance = [NSCCatalystStatusItem new];
    instance->_target = [NSCCatalystStatusTarget new];
    instance->_target.handler = handler;
    id bar = ((NSCSendId)objc_msgSend)(NSClassFromString(@"NSStatusBar"), NSSelectorFromString(@"systemStatusBar"));
    instance->_statusItem = ((id (*)(id, SEL, CGFloat))objc_msgSend)(bar, NSSelectorFromString(@"statusItemWithLength:"), NSCVariableStatusItemLength);
    id button = ((NSCSendId)objc_msgSend)(instance->_statusItem, NSSelectorFromString(@"button"));
    UIImage *image = [[UIImage systemImageNamed:symbol] imageWithTintColor:UIColor.blackColor renderingMode:UIImageRenderingModeAlwaysOriginal];
    id nsImage = ((id (*)(id, SEL, id))objc_msgSend)([NSClassFromString(@"NSImage") alloc], NSSelectorFromString(@"initWithData:"), UIImagePNGRepresentation(image));
    ((void (*)(id, SEL, CGSize))objc_msgSend)(nsImage, NSSelectorFromString(@"setSize:"), CGSizeMake(18, 18));
    ((NSCSendBool)objc_msgSend)(nsImage, NSSelectorFromString(@"setTemplate:"), YES);
    ((NSCSendObject)objc_msgSend)(button, NSSelectorFromString(@"setImage:"), nsImage);
    if (tooltip) {
        ((NSCSendObject)objc_msgSend)(button, NSSelectorFromString(@"setToolTip:"), tooltip);
    }
    [instance setItems:items];
    return instance;
#else
    return nil;
#endif
}

- (void)setItems:(NSArray<NSDictionary<NSString *, id> *> *)items {
#if TARGET_OS_MACCATALYST
    if (!_statusItem) {
        return;
    }
    id menu = ((id (*)(id, SEL, id))objc_msgSend)([NSClassFromString(@"NSMenu") alloc], NSSelectorFromString(@"initWithTitle:"), @"");
    // the items say for themselves if they are enabled
    ((NSCSendBool)objc_msgSend)(menu, NSSelectorFromString(@"setAutoenablesItems:"), NO);
    for (NSDictionary<NSString *, id> *item in items) {
        if ([item[@"separator"] boolValue]) {
            ((NSCSendObject)objc_msgSend)(menu, NSSelectorFromString(@"addItem:"), ((NSCSendId)objc_msgSend)(NSClassFromString(@"NSMenuItem"), NSSelectorFromString(@"separatorItem")));
            continue;
        }
        id menuItem = ((id (*)(id, SEL, id, SEL, id))objc_msgSend)(menu, NSSelectorFromString(@"addItemWithTitle:action:keyEquivalent:"), item[@"title"] ?: @"", @selector(itemChosen:), @"");
        ((NSCSendObject)objc_msgSend)(menuItem, NSSelectorFromString(@"setTarget:"), _target);
        ((NSCSendObject)objc_msgSend)(menuItem, NSSelectorFromString(@"setRepresentedObject:"), item[@"id"]);
        ((NSCSendBool)objc_msgSend)(menuItem, NSSelectorFromString(@"setEnabled:"), item[@"enabled"] ? [item[@"enabled"] boolValue] : YES);
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(menuItem, NSSelectorFromString(@"setState:"), [item[@"checked"] boolValue] ? 1 : 0);
    }
    ((NSCSendObject)objc_msgSend)(_statusItem, NSSelectorFromString(@"setMenu:"), menu);
#endif
}

- (void)remove {
#if TARGET_OS_MACCATALYST
    if (_statusItem) {
        id bar = ((NSCSendId)objc_msgSend)(NSClassFromString(@"NSStatusBar"), NSSelectorFromString(@"systemStatusBar"));
        ((NSCSendObject)objc_msgSend)(bar, NSSelectorFromString(@"removeStatusItem:"), _statusItem);
        _statusItem = nil;
        _target = nil;
    }
#endif
}

@end
