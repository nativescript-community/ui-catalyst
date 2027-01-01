// platforms/ios/src/NSCCatalyst.h
declare class NSCCatalystEvent extends NSObject {
    readonly kind: number;
    readonly phase: number;
    readonly location: CGPoint;
    readonly deltaX: number;
    readonly deltaY: number;
    readonly scale: number;
    readonly scaleDelta: number;
    readonly rotation: number;
    readonly rotationDelta: number;
    readonly precise: boolean;
    readonly inertia: boolean;
    readonly modifiers: number;
    readonly clickCount: number;
}

declare class NSCCatalystInput extends NSObject {
    static startForViewKindsDragKeysConsumeSecondaryHandler(
        view: UIView,
        kinds: number,
        dragKeys: number,
        consumeSecondary: boolean,
        handler: (event: NSCCatalystEvent) => void
    ): NSCCatalystInput | null;
    static currentModifiers(): number;
    setKinds(kinds: number): void;
    stop(): void;
}

declare class NSCCatalystWindow extends NSObject {
    /** CGRectNull (infinite origin) when there is no window. */
    static frame(): CGRect;
    static setFrame(frame: CGRect): boolean;
    static setMinimumSizeMaximumSize(minimum: CGSize, maximum: CGSize): boolean;
    /** CGRectNull when `frame` is not a finite rectangle. */
    static constrainedFrameMinimumSizeMaximumSize(frame: CGRect, minimum: CGSize, maximum: CGSize): CGRect;
    static observeFrame(handler: (frame: CGRect) => void): any;
    static stopObserving(token: any): void;
}

// platforms/ios/src/NSCCatalystApp.h
declare class NSCCatalystApp extends NSObject {
    static setCloseHidesWindow(hides: boolean): void;
    static closeHidesWindow(): boolean;
    static showWindow(): void;
    static hideWindow(): void;
    static windowHidden(): boolean;
    static quit(): void;
}

declare class NSCCatalystStatusItem extends NSObject {
    static createWithSymbolTooltipItemsHandler(symbol: string, tooltip: string | null, items: NSArray<NSDictionary<string, any>>, handler: (identifier: string) => void): NSCCatalystStatusItem | null;
    setItems(items: NSArray<NSDictionary<string, any>>): void;
    remove(): void;
}
