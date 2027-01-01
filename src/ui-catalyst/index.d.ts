import type { View } from '@nativescript/core';
import type { CatalystBase, CatalystModifiers, CatalystOptions, CatalystRect, CatalystSize, CatalystWindowOptions } from './index.common';

export * from './index.common';

/** True when the app runs as a Mac Catalyst app: the only place the input and the window functions do something. */
export const isCatalyst: boolean;

/**
 * Mouse and trackpad input of one view (any NativeScript view): typed events for the wheel and trackpad scroll, pinch, rotation, clicks, the secondary button, hover
 * and the modifier keys. The native side installs only what has a listener. It does nothing, and never calls a listener, outside Mac Catalyst (iOS, iPadOS, Android).
 *
 * ```ts
 * const catalyst = Catalyst.attach(view);
 * catalyst.on('scroll', (e) => console.log(e.deltaY, e.precise));
 * catalyst.on('secondaryClick', (e) => showMenu(e.point));
 * // later: catalyst.detach();
 * ```
 */
export class Catalyst extends CatalystBase {
    /** Attaches to `view`; if its native view does not exist yet, when it is loaded. */
    static attach(view: View, options?: CatalystOptions): Catalyst;
    /** Whether the native input is installed: only on Mac Catalyst, once the view has its native view. */
    readonly active: boolean;
    /** The modifier keys held now (all false outside Mac Catalyst). */
    readonly modifiers: CatalystModifiers;
    /** Stops the input and forgets the listeners. */
    detach(): void;
    protected listenersChanged(): void;
}

/** The frame of the window in the system's frame (points, (0, 0) at the top-left of the main display); null outside Mac Catalyst or without a window. */
export function getWindowFrame(): CatalystRect | null;
/** Moves and resizes the window, the frame being made safe first (within the size limits and the screens, reachable). False when it could not. */
export function setWindowFrame(frame: CatalystRect): boolean;
/** The smallest and largest size the user can give the window. False outside Mac Catalyst or without a window. */
export function setWindowSizeLimits(limits: { minSize?: CatalystSize; maxSize?: CatalystSize }): boolean;
/** Saves the frame of the window under `key` (default `'ui-catalyst.windowFrame'`) in the app settings. */
export function saveWindowFrame(key?: string): boolean;
/** Puts the window back where `saveWindowFrame(key)` saved it, in a safe frame. False when nothing is saved or it cannot be done. */
export function restoreWindowFrame(key?: string): boolean;
/** Forgets the frame saved under `key`. */
export function clearWindowFrame(key?: string): void;
/**
 * The automatic window: size limits, the size of the first launch, the frame saved on each move and restored at the next launch.
 * Call it early: it waits for the first frame of the app. Returns a function that stops it.
 */
export function configureWindow(options?: CatalystWindowOptions): () => void;
