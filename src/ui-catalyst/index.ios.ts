import { Application, ApplicationSettings, View } from '@nativescript/core';
import {
    CLICK_TOLERANCE,
    CatalystBase,
    CatalystEventName,
    CatalystModifiers,
    CatalystOptions,
    CatalystPhase,
    CatalystPoint,
    CatalystRect,
    CatalystMenuItem,
    CatalystSize,
    CatalystStatusItemOptions,
    CatalystWindowOptions,
    DEFAULT_WINDOW_KEY,
    flagsFromKeys,
    modifiersFromFlags
} from './index.common';

export * from './index.common';

// isMacCatalystApp is not always in the runtime metadata: fall back to the KVC key
function detectCatalyst() {
    try {
        const info = NSProcessInfo.processInfo;
        return typeof info.macCatalystApp === 'boolean' ? info.macCatalystApp : !!info.valueForKey('macCatalystApp');
    } catch (error) {
        return false;
    }
}
/** True when the app runs as a Mac Catalyst app: the only place the input and the window functions do something. */
export const isCatalyst = detectCatalyst();

// NSCCatalystKind
const KIND_SCROLL = 0;
const KIND_PINCH = 1;
const KIND_ROTATE = 2;
const KIND_CLICK = 3;
const KIND_DOUBLE_CLICK = 4;
const KIND_SECONDARY_DOWN = 5;
const KIND_SECONDARY_DRAGGED = 6;
const KIND_SECONDARY_UP = 7;
const KIND_MODIFIER_DRAG = 8;
const KIND_HOVER = 9;
const KIND_MODIFIERS_CHANGED = 10;

const PHASES: CatalystPhase[] = ['began', 'changed', 'ended'];

// the native kinds each event needs
const EVENT_KINDS: Record<CatalystEventName, number[]> = {
    scroll: [KIND_SCROLL],
    pinch: [KIND_PINCH],
    rotate: [KIND_ROTATE],
    click: [KIND_CLICK],
    doubleClick: [KIND_DOUBLE_CLICK],
    // a click is a press that did not move: the moves have to be seen
    secondaryClick: [KIND_SECONDARY_DOWN, KIND_SECONDARY_DRAGGED, KIND_SECONDARY_UP],
    secondaryDrag: [KIND_SECONDARY_DOWN, KIND_SECONDARY_DRAGGED, KIND_SECONDARY_UP],
    modifierDrag: [KIND_MODIFIER_DRAG],
    hover: [KIND_HOVER],
    modifiersChange: [KIND_MODIFIERS_CHANGED]
};

// A Catalyst lives as long as its view even when the app keeps no reference to it (`Catalyst.attach(view).on(...)`): the native input only holds it weakly,
// so that the view and the input do not keep each other alive.
const attached = new WeakMap<View, Catalyst>();

/**
 * Mouse and trackpad input of one view. See `index.d.ts`. The native side reports plain events and installs only what has a listener;
 * what comes out of them (the phases of a secondary drag, a secondary click) is made here.
 */
export class Catalyst extends CatalystBase {
    static attach(view: View, options: CatalystOptions = {}) {
        const catalyst = new Catalyst(view, options);
        if (isCatalyst) {
            attached.set(view, catalyst);
        }
        catalyst.attachToView();
        return catalyst;
    }

    private input: NSCCatalystInput | null = null;
    private detached = false;
    private onLoaded: (() => void) | null = null;

    // the secondary button: where it went down, where it was last, whether it moved enough to be a drag
    private secondaryDown: CatalystPoint | null = null;
    private secondaryLast: CatalystPoint | null = null;
    private secondaryDragging = false;
    // the modifier drag
    private dragStart: CatalystPoint | null = null;
    private dragLast: CatalystPoint | null = null;

    get active() {
        return !!this.input;
    }

    get modifiers(): CatalystModifiers {
        return modifiersFromFlags(isCatalyst ? NSCCatalystInput.currentModifiers() : 0);
    }

    private attachToView() {
        if (!isCatalyst) {
            return;
        }
        if (this.view.nativeViewProtected) {
            this.start();
        } else {
            this.onLoaded = () => {
                this.onLoaded = null;
                this.start();
            };
            this.view.once(View.loadedEvent, this.onLoaded);
        }
    }

    private start() {
        const native = this.view.nativeViewProtected;
        if (this.detached || this.input || !(native instanceof UIView)) {
            return;
        }
        // the native input lives as long as the view: the callback does not keep this alive
        const self = new WeakRef(this);
        this.input = NSCCatalystInput.startForViewKindsDragKeysConsumeSecondaryHandler(
            native,
            this.kinds(),
            flagsFromKeys(this.options.dragKeys ?? ['alt']),
            this.options.consumeSecondary ?? true,
            (event) => {
                try {
                    self.deref()?.onNativeEvent(event);
                } catch (error) {
                    console.error('ui-catalyst', error);
                }
            }
        );
    }

    detach() {
        this.detached = true;
        if (attached.get(this.view) === this) {
            attached.delete(this.view);
        }
        if (this.onLoaded) {
            this.view.off(View.loadedEvent, this.onLoaded);
            this.onLoaded = null;
        }
        try {
            this.input?.stop();
        } catch (error) {
            // the view is gone
        }
        this.input = null;
        this.clearListeners();
    }

    protected listenersChanged() {
        this.input?.setKinds(this.kinds());
    }

    private kinds() {
        let mask = 0;
        for (const event of Object.keys(EVENT_KINDS) as CatalystEventName[]) {
            if (this.hasListeners(event)) {
                for (const kind of EVENT_KINDS[event]) {
                    mask |= 1 << kind;
                }
            }
        }
        return mask;
    }

    private onNativeEvent(event: NSCCatalystEvent) {
        const { view } = this;
        const point = { x: event.location.x, y: event.location.y };
        const modifiers = modifiersFromFlags(event.modifiers);
        const phase = PHASES[event.phase] ?? 'ended';
        switch (event.kind) {
            case KIND_SCROLL:
                this.emit('scroll', { view, point, modifiers, phase, deltaX: event.deltaX, deltaY: event.deltaY, precise: event.precise, inertia: event.inertia });
                break;
            case KIND_PINCH:
                this.emit('pinch', { view, point, modifiers, phase, scale: event.scale, scaleDelta: event.scaleDelta });
                break;
            case KIND_ROTATE:
                this.emit('rotate', { view, point, modifiers, phase, rotation: event.rotation, rotationDelta: event.rotationDelta });
                break;
            case KIND_CLICK:
                this.emit('click', { view, point, modifiers, clickCount: event.clickCount });
                break;
            case KIND_DOUBLE_CLICK:
                this.emit('doubleClick', { view, point, modifiers, clickCount: event.clickCount });
                break;
            case KIND_SECONDARY_DOWN:
                this.secondaryDown = point;
                this.secondaryLast = point;
                this.secondaryDragging = false;
                break;
            case KIND_SECONDARY_DRAGGED: {
                const down = this.secondaryDown;
                const last = this.secondaryLast;
                if (!down || !last || (!this.secondaryDragging && Math.hypot(point.x - down.x, point.y - down.y) < CLICK_TOLERANCE)) {
                    break;
                }
                const began = !this.secondaryDragging;
                this.secondaryDragging = true;
                this.secondaryLast = point;
                this.emit('secondaryDrag', { view, point, modifiers, phase: began ? 'began' : 'changed', startPoint: down, delta: { x: point.x - last.x, y: point.y - last.y } });
                break;
            }
            case KIND_SECONDARY_UP: {
                const down = this.secondaryDown;
                const dragging = this.secondaryDragging;
                this.secondaryDown = this.secondaryLast = null;
                this.secondaryDragging = false;
                if (!down) {
                    break;
                }
                if (dragging) {
                    this.emit('secondaryDrag', { view, point, modifiers, phase: 'ended', startPoint: down, delta: { x: 0, y: 0 } });
                } else {
                    this.emit('secondaryClick', { view, point: down, modifiers });
                }
                break;
            }
            case KIND_MODIFIER_DRAG: {
                if (phase === 'began') {
                    this.dragStart = this.dragLast = point;
                }
                const start = this.dragStart ?? point;
                const last = this.dragLast ?? point;
                this.dragLast = point;
                if (phase === 'ended') {
                    this.dragStart = this.dragLast = null;
                }
                this.emit('modifierDrag', { view, point, modifiers, phase, startPoint: start, delta: phase === 'changed' ? { x: point.x - last.x, y: point.y - last.y } : { x: 0, y: 0 } });
                break;
            }
            case KIND_HOVER:
                this.emit('hover', { view, point, modifiers, phase });
                break;
            case KIND_MODIFIERS_CHANGED:
                this.emit('modifiersChange', { view, modifiers });
                break;
        }
    }
}

// ---- the window

/** The limits `configureWindow` set, the frame of `restoreWindowFrame` being made to fit them. */
let windowMinSize: CatalystSize | undefined;
let windowMaxSize: CatalystSize | undefined;

function frameOf(rect: CGRect): CatalystRect | null {
    const { origin, size } = rect;
    if (![origin.x, origin.y, size.width, size.height].every(Number.isFinite) || size.width <= 0 || size.height <= 0) {
        return null;
    }
    return { x: origin.x, y: origin.y, width: size.width, height: size.height };
}

function readFrame(key: string): CatalystRect | null {
    try {
        const value = JSON.parse(ApplicationSettings.getString(key, 'null'));
        if (Array.isArray(value) && value.length === 4 && value.every((n) => typeof n === 'number' && Number.isFinite(n)) && value[2] > 0 && value[3] > 0) {
            return { x: value[0], y: value[1], width: value[2], height: value[3] };
        }
    } catch (error) {
        // not a frame
    }
    return null;
}

function sizeOf(size: CatalystSize | undefined) {
    return CGSizeMake(size?.width ?? 0, size?.height ?? 0);
}

/** The frame of the window in the system's frame (points, (0, 0) at the top-left of the main display); null outside Mac Catalyst or without a window. */
export function getWindowFrame(): CatalystRect | null {
    return isCatalyst ? frameOf(NSCCatalystWindow.frame()) : null;
}

/**
 * Moves and resizes the window. The frame is made safe first: within the size limits and the screens, and where it can be reached (see `restore` of `CatalystWindowOptions`).
 * Returns false outside Mac Catalyst, without a window, or with a frame that is not one.
 */
export function setWindowFrame(frame: CatalystRect): boolean {
    if (!isCatalyst) {
        return false;
    }
    const safe = frameOf(NSCCatalystWindow.constrainedFrameMinimumSizeMaximumSize(CGRectMake(frame.x, frame.y, frame.width, frame.height), sizeOf(windowMinSize), sizeOf(windowMaxSize)));
    return !!safe && NSCCatalystWindow.setFrame(CGRectMake(safe.x, safe.y, safe.width, safe.height));
}

/** Sets the smallest and largest size the user can give the window (none to leave it as it is). Returns false outside Mac Catalyst or without a window. */
export function setWindowSizeLimits(limits: { minSize?: CatalystSize; maxSize?: CatalystSize }): boolean {
    if (!isCatalyst) {
        return false;
    }
    windowMinSize = limits.minSize;
    windowMaxSize = limits.maxSize;
    return NSCCatalystWindow.setMinimumSizeMaximumSize(sizeOf(windowMinSize), sizeOf(windowMaxSize));
}

/** Saves the frame of the window under `key` (in the app settings). Returns false when there is no window to save. */
export function saveWindowFrame(key: string = DEFAULT_WINDOW_KEY): boolean {
    const frame = getWindowFrame();
    if (!frame) {
        return false;
    }
    ApplicationSettings.setString(key, JSON.stringify([frame.x, frame.y, frame.width, frame.height]));
    // a kill (a quit does not tell the app either) would lose what the defaults have not written yet
    ApplicationSettings.flush();
    return true;
}

/** Puts the window back where `saveWindowFrame(key)` saved it, in a safe frame (see `setWindowFrame`). Returns false when nothing is saved or it cannot be done. */
export function restoreWindowFrame(key: string = DEFAULT_WINDOW_KEY): boolean {
    const saved = isCatalyst ? readFrame(key) : null;
    return !!saved && setWindowFrame(saved);
}

/** Forgets the frame saved under `key`. */
export function clearWindowFrame(key: string = DEFAULT_WINDOW_KEY) {
    ApplicationSettings.remove(key);
}

function applyWindowOptions(options: CatalystWindowOptions, onObserver: (token: any) => void, isStopped: () => boolean) {
    const { autoSave = true, key = DEFAULT_WINDOW_KEY, maxSize, minSize, restore = true, startSize } = options;
    // sizeRestrictions is there on Mac Catalyst only, and once the window exists
    if (!setWindowSizeLimits({ minSize, maxSize })) {
        return;
    }
    if (autoSave) {
        let timer: ReturnType<typeof setTimeout>;
        // a quit does not reach the exit event: save after each move or resize
        onObserver(
            NSCCatalystWindow.observeFrame(() => {
                clearTimeout(timer);
                timer = setTimeout(() => !isStopped() && saveWindowFrame(key), 500);
            })
        );
    }
    if (restore && restoreWindowFrame(key)) {
        return;
    }
    if (startSize) {
        // no API sets the size of the window the system opens: pin it, then relax
        NSCCatalystWindow.setMinimumSizeMaximumSize(sizeOf(startSize), sizeOf(startSize));
        setTimeout(() => setWindowSizeLimits({ minSize, maxSize }), 300);
    }
}

/**
 * The automatic window: size limits, the size of the first launch, the frame saved on each move and restored at the next launch. Call it early (`app.ts`):
 * it waits for the first frame of the app. Returns a function that stops saving. Does nothing outside Mac Catalyst.
 */
export function configureWindow(options: CatalystWindowOptions = {}): () => void {
    if (!isCatalyst) {
        return () => {};
    }
    let token: any = null;
    let stopped = false;
    const apply = () => {
        if (!stopped) {
            applyWindowOptions(
                options,
                (observer) => {
                    token = observer;
                },
                () => stopped
            );
        }
    };
    const displayed = () => {
        Application.off(Application.displayedEvent, displayed);
        apply();
    };
    if (Application.getRootView()) {
        // the app is already on screen
        setTimeout(apply);
    } else {
        Application.on(Application.displayedEvent, displayed);
    }
    return () => {
        stopped = true;
        Application.off(Application.displayedEvent, displayed);
        if (token) {
            NSCCatalystWindow.stopObserving(token);
            token = null;
        }
    };
}

// ---- the app

/** The window being hidden instead of closed, and the Dock icon going with it. See `index.d.ts`. */
export function setCloseHidesWindow(hides: boolean) {
    if (isCatalyst) {
        NSCCatalystApp.setCloseHidesWindow(hides);
    }
}

export function showWindow() {
    if (isCatalyst) {
        NSCCatalystApp.showWindow();
    }
}

export function hideWindow() {
    if (isCatalyst) {
        NSCCatalystApp.hideWindow();
    }
}

export function isWindowHidden(): boolean {
    return isCatalyst && NSCCatalystApp.windowHidden();
}

export function quitApp() {
    if (isCatalyst) {
        NSCCatalystApp.quit();
    }
}

function nativeItems(items: CatalystMenuItem[]) {
    return NSArray.arrayWithArray(items as never);
}

/** An item of the menu bar with a menu. Inert outside Mac Catalyst. */
export class CatalystStatusItem {
    private native: NSCCatalystStatusItem | null = null;

    constructor(options: CatalystStatusItemOptions) {
        if (isCatalyst) {
            this.native = NSCCatalystStatusItem.createWithSymbolTooltipItemsHandler(options.symbol, options.tooltip ?? null, nativeItems(options.items), options.onSelect);
        }
    }

    /** Replaces the menu. */
    setItems(items: CatalystMenuItem[]) {
        this.native?.setItems(nativeItems(items));
    }

    /** Takes the item out of the menu bar. */
    remove() {
        this.native?.remove();
        this.native = null;
    }
}
