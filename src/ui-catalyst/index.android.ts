import { CatalystBase, CatalystMenuItem, CatalystModifiers, CatalystOptions, CatalystRect, CatalystSize, CatalystStatusItemOptions, CatalystWindowOptions, DEFAULT_WINDOW_KEY } from './index.common';
import type { View } from '@nativescript/core';

export * from './index.common';

/** True when the app runs as a Mac Catalyst app: never on Android. */
export const isCatalyst = false;

/** Mouse and trackpad input does not exist on Android: the listeners are kept and never called. */
export class Catalyst extends CatalystBase {
    static attach(view: View, options: CatalystOptions = {}) {
        return new Catalyst(view, options);
    }

    get active() {
        return false;
    }

    get modifiers(): CatalystModifiers {
        return { shift: false, alt: false, ctrl: false, cmd: false, capsLock: false };
    }

    detach() {
        this.clearListeners();
    }

    protected listenersChanged() {}
}

export function getWindowFrame(): CatalystRect | null {
    return null;
}
export function setWindowFrame(frame: CatalystRect) {
    return false;
}
export function setWindowSizeLimits(limits: { minSize?: CatalystSize; maxSize?: CatalystSize }) {
    return false;
}
export function saveWindowFrame(key: string = DEFAULT_WINDOW_KEY) {
    return false;
}
export function restoreWindowFrame(key: string = DEFAULT_WINDOW_KEY) {
    return false;
}
export function clearWindowFrame(key: string = DEFAULT_WINDOW_KEY) {}
export function configureWindow(options: CatalystWindowOptions = {}) {
    return () => {};
}

export function setCloseHidesWindow(hides: boolean) {}
export function showWindow() {}
export function hideWindow() {}
export function isWindowHidden() {
    return false;
}
export function quitApp() {}

/** There is no menu bar on Android: nothing is shown. */
export class CatalystStatusItem {
    constructor(options: CatalystStatusItemOptions) {}
    setItems(items: CatalystMenuItem[]) {}
    remove() {}
}
