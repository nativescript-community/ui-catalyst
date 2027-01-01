import type { View } from '@nativescript/core';

/** A point in the view's own coordinates, in dip (UIKit points). */
export interface CatalystPoint {
    x: number;
    y: number;
}

/** The modifier keys held. */
export interface CatalystModifiers {
    shift: boolean;
    alt: boolean;
    ctrl: boolean;
    /** The command key. */
    cmd: boolean;
    capsLock: boolean;
}

export type CatalystKey = 'shift' | 'alt' | 'ctrl' | 'cmd';

/** `began` and `ended` come once, `changed` as long as it goes on. */
export type CatalystPhase = 'began' | 'changed' | 'ended';

export interface CatalystEventBase {
    /** The view the input is attached to. */
    view: View;
    /** Where the cursor is, in the view's coordinates. */
    point: CatalystPoint;
    /** The modifier keys held when it happened. */
    modifiers: CatalystModifiers;
}

/**
 * A mouse wheel or a trackpad two-finger scroll. The deltas are the translation since the previous event, in points, as UIKit reports it:
 * positive `deltaY` is the content moving down (the fingers going down), which is a wheel turned away from you.
 * `point` is where the cursor was when the scroll began. `began` and `ended` carry no delta.
 */
export interface CatalystScrollEvent extends CatalystEventBase {
    phase: CatalystPhase;
    deltaX: number;
    deltaY: number;
    /** A trackpad or a smooth wheel (`true`) or a notched mouse wheel (`false`, a notch is a few points). */
    precise: boolean;
    /** The trackpad keeps scrolling by itself after the fingers left it. */
    inertia: boolean;
}

/** A trackpad pinch. `point` is its centre. */
export interface CatalystPinchEvent extends CatalystEventBase {
    phase: CatalystPhase;
    /** Since `began` (1 is no change). */
    scale: number;
    /** Since the previous event: multiply the current size by it (1 is no change). */
    scaleDelta: number;
}

/** A trackpad rotation, radians, clockwise positive. `point` is its centre. */
export interface CatalystRotateEvent extends CatalystEventBase {
    phase: CatalystPhase;
    /** Since `began`. */
    rotation: number;
    /** Since the previous event. */
    rotationDelta: number;
}

/** A primary button click, or the second click of a double click (`clickCount` 2). A double click is a `click` first and a `doubleClick` after it. */
export interface CatalystClickEvent extends CatalystEventBase {
    clickCount: number;
}

/** The secondary (right) button pressed and released without moving. */
export interface CatalystSecondaryClickEvent extends CatalystEventBase {}

/**
 * A drag with the secondary button (`secondaryDrag`), or with the primary button while the drag keys are held (`modifierDrag`).
 * `began` comes once the pointer moved a few points from where it was pressed (`startPoint`); that first `delta` is the move since `startPoint`.
 */
export interface CatalystDragEvent extends CatalystEventBase {
    phase: CatalystPhase;
    /** Where the button went down. */
    startPoint: CatalystPoint;
    /** The move since the previous event. */
    delta: CatalystPoint;
}

/** The cursor entered (`began`), moved over (`changed`) or left (`ended`) the view. */
export interface CatalystHoverEvent extends CatalystEventBase {
    phase: CatalystPhase;
}

/** A modifier key went down or up. It is the keyboard of the app, not of the view. */
export interface CatalystModifiersEvent {
    view: View;
    modifiers: CatalystModifiers;
}

export interface CatalystEventMap {
    scroll: CatalystScrollEvent;
    pinch: CatalystPinchEvent;
    rotate: CatalystRotateEvent;
    click: CatalystClickEvent;
    doubleClick: CatalystClickEvent;
    secondaryClick: CatalystSecondaryClickEvent;
    secondaryDrag: CatalystDragEvent;
    modifierDrag: CatalystDragEvent;
    hover: CatalystHoverEvent;
    modifiersChange: CatalystModifiersEvent;
}

export type CatalystEventName = keyof CatalystEventMap;

export interface CatalystOptions {
    /**
     * The keys that must all be held for a primary button drag to be a `modifierDrag`. A drag without them is never reported, it stays the view's own.
     * Default `['alt']`.
     */
    dragKeys?: CatalystKey[];
    /**
     * A view with a `secondaryClick` or `secondaryDrag` listener takes the right button presses landing on it: they no longer open UIKit's context menu. Default true.
     */
    consumeSecondary?: boolean;
}

export interface CatalystRect {
    x: number;
    y: number;
    width: number;
    height: number;
}

export interface CatalystSize {
    width: number;
    height: number;
}

export interface CatalystWindowOptions {
    /** The settings key the frame is saved under, the frame of the window being an array `[x, y, width, height]` as JSON. Default `'ui-catalyst.windowFrame'`. */
    key?: string;
    /** Bring the window back to its saved place and size when the app starts (on Mac Catalyst only), a frame that would leave it out of reach being moved onto a screen first. Default true. */
    restore?: boolean;
    /** Save the frame each time the window moves or is resized (a quit does not tell the app, so the frame cannot be saved then). Default true. */
    autoSave?: boolean;
    /** The size of the window on the first launch, when no frame is saved. Without it the system picks one. */
    startSize?: CatalystSize;
    /** The smallest size the user can give the window. */
    minSize?: CatalystSize;
    /** The largest size the user can give the window, none by default. */
    maxSize?: CatalystSize;
}

/** An entry of the menu of a status item (the menu bar). A `separator` is a line, the other fields do not apply to it. */
export interface CatalystMenuItem {
    /** What `onSelect` gets when the entry is chosen. */
    id?: string;
    title?: string;
    /** Default true. */
    enabled?: boolean;
    /** A check mark in front of the title. Default false. */
    checked?: boolean;
    separator?: boolean;
}

export interface CatalystStatusItemOptions {
    /** The name of an SF Symbol, drawn as a template image (it follows the light or dark menu bar). */
    symbol: string;
    tooltip?: string;
    items: CatalystMenuItem[];
    onSelect: (id: string) => void;
}

/** The saved frame (and the settings key) the functions use when none is given. */
export const DEFAULT_WINDOW_KEY = 'ui-catalyst.windowFrame';

/** A secondary press moving less than this (points) is a click, not a drag. */
export const CLICK_TOLERANCE = 3;

// the bits of UIKeyModifierFlags (which NSEventModifierFlags shares)
const CAPS_LOCK = 1 << 16;
const SHIFT = 1 << 17;
const CTRL = 1 << 18;
const ALT = 1 << 19;
const CMD = 1 << 20;

export const KEY_FLAGS: Record<CatalystKey, number> = { shift: SHIFT, alt: ALT, ctrl: CTRL, cmd: CMD };

export function modifiersFromFlags(flags: number): CatalystModifiers {
    return { shift: (flags & SHIFT) !== 0, alt: (flags & ALT) !== 0, ctrl: (flags & CTRL) !== 0, cmd: (flags & CMD) !== 0, capsLock: (flags & CAPS_LOCK) !== 0 };
}

export function flagsFromKeys(keys: CatalystKey[]) {
    return keys.reduce((flags, key) => flags | (KEY_FLAGS[key] ?? 0), 0);
}

/** The listeners of a `Catalyst`, and what a subclass does when they change. */
export abstract class CatalystBase {
    private listeners = new Map<string, Set<{ callback: (event: any) => void; thisArg?: any }>>();

    constructor(
        readonly view: View,
        readonly options: CatalystOptions = {}
    ) {}

    /** Whether the native input is installed: only on Mac Catalyst, once the view has its native view. */
    abstract readonly active: boolean;
    /** The modifier keys held now. */
    abstract readonly modifiers: CatalystModifiers;
    /** Stops the input and forgets the listeners. */
    abstract detach(): void;

    /** The events some listener asks for: a subclass installs the native side of these only. */
    protected abstract listenersChanged(): void;

    /** Listens to `event`; returns a function that stops listening. */
    on<K extends CatalystEventName>(event: K, callback: (event: CatalystEventMap[K]) => void, thisArg?: any): () => void {
        let set = this.listeners.get(event);
        if (!set) {
            set = new Set();
            this.listeners.set(event, set);
        }
        const entry = { callback, thisArg };
        set.add(entry);
        this.listenersChanged();
        return () => {
            if (set.delete(entry)) {
                this.listenersChanged();
            }
        };
    }

    /** Stops listening to `event` with `callback`, or with every callback when none is given. */
    off<K extends CatalystEventName>(event: K, callback?: (event: CatalystEventMap[K]) => void, thisArg?: any) {
        const set = this.listeners.get(event);
        if (!set) {
            return;
        }
        for (const entry of [...set]) {
            if (!callback || (entry.callback === callback && (thisArg === undefined || entry.thisArg === thisArg))) {
                set.delete(entry);
            }
        }
        this.listenersChanged();
    }

    protected hasListeners(event: CatalystEventName) {
        return (this.listeners.get(event)?.size ?? 0) > 0;
    }

    protected clearListeners() {
        this.listeners.clear();
    }

    protected emit<K extends CatalystEventName>(event: K, data: CatalystEventMap[K]) {
        const set = this.listeners.get(event);
        if (!set) {
            return;
        }
        // a callback may stop listening while it runs, and one failing never reaches UIKit nor the others
        for (const { callback, thisArg } of [...set]) {
            try {
                callback.call(thisArg, data);
            } catch (error) {
                console.error('ui-catalyst', event, error);
            }
        }
    }
}
