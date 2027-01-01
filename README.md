<!-- ⚠️ This README has been generated from the file(s) "blueprint.md" ⚠️-->
[](#nativescript-communityui-catalyst)

# @nativescript-community/ui-catalyst

Mouse, trackpad, keyboard modifiers and window management for NativeScript apps on **Mac Catalyst**. It attaches to any NativeScript `View` and gives typed events; it knows nothing about what the view is or what the events are for (a canvas, a list, a custom view): what they mean is the app's.

| Input | Event |
| --- | --- |
| mouse wheel, two-finger trackpad scroll | `scroll` (`precise` tells the trackpad from a notched wheel, `inertia` the coasting after the fingers left) |
| trackpad pinch | `pinch` (scale, centre, phase) |
| trackpad rotation | `rotate` (radians, centre, phase) |
| left click, double click | `click`, `doubleClick` (with the modifier keys held) |
| right click | `secondaryClick` |
| right-button drag | `secondaryDrag` (phase, start point, delta) |
| left-drag with a key held (option by default) | `modifierDrag` (a drag without the key stays the view's own) |
| cursor over the view | `hover` (enter, move, leave) |
| shift, option, control, command | `modifiersChange`, and `catalyst.modifiers` at any time |
| window | `configureWindow`, `saveWindowFrame(key)`, `restoreWindowFrame(key)`, size limits |
| app | a menu bar item with a menu (`CatalystStatusItem`), the window hidden instead of closed with the app out of the Dock (`setCloseHidesWindow`), `showWindow`, `quitApp` |

Everything is a no-op outside Mac Catalyst (iOS, iPadOS, Android): no platform check is needed in the app, listeners are simply never called and `isCatalyst` is `false`.


[](#installation)

## Installation

```
ns plugin add @nativescript-community/ui-catalyst
```

Add the indirect input events key to the iOS `App_Resources/iOS/Info.plist`, without it the Mac cursor arrives as plain touches and the scroll and pinch events do not reach the view:

```xml
<key>UIApplicationSupportsIndirectInputEvents</key>
<true/>
```

The native part (`platforms/ios/src`, three Objective-C classes `NSCCatalystInput`, `NSCCatalystEvent`, `NSCCatalystWindow` and their module map) is built into the app by the NativeScript CLI.


[](#usage)

## Usage

### Input

Attach once the view exists (if its native view does not exist yet, `attach` waits for `loaded`), listen to what you need, call `detach()` when done. Only the events that have a listener cost anything natively.

```ts
import { Catalyst } from '@nativescript-community/ui-catalyst';

const catalyst = Catalyst.attach(view);

catalyst.on('scroll', (e) => {
    // e.point: the cursor, e.deltaX / e.deltaY: points since the last event
    if (e.modifiers.cmd) {
        zoomBy(-e.deltaY, e.point);
    }
});
catalyst.on('pinch', (e) => zoomBy(Math.log2(e.scaleDelta), e.point));
catalyst.on('rotate', (e) => rotateBy(e.rotationDelta));
catalyst.on('secondaryClick', (e) => showMenu(e.point));
catalyst.on('hover', (e) => (e.phase === 'ended' ? hideCursorInfo() : showCursorInfo(e.point)));

// each `on` returns the function that stops listening
const off = catalyst.on('doubleClick', (e) => zoomIn(e.point));
off();

// on unloaded / destroy
catalyst.detach();
```

`Catalyst.attach(view, { dragKeys: ['alt'], consumeSecondary: true })`: see the options below.

Points are in dip (UIKit points) in the view's own coordinates.

Any view works, so does a transparent overlay: `Catalyst.attach(scrim).on('click', close)` is a click-outside for a sheet whose scrim is a view of its own. The plugin does not ship a dedicated helper for a given sheet library.

### Window

The window is the app's window, not a view's.

```ts
import { configureWindow, saveWindowFrame, restoreWindowFrame } from '@nativescript-community/ui-catalyst';

// the automatic way, early in app.ts: limits, first-launch size, saved on each move, restored at the next launch
configureWindow({ key: 'window_frame', startSize: { width: 480, height: 900 }, minSize: { width: 380, height: 600 } });

// or by hand
saveWindowFrame('main');
restoreWindowFrame('main');
```

A saved frame is made safe before it is restored: its size is held within the limits and the screens, and a frame that leaves the window out of reach (a screen that was unplugged, a title bar under the menu bar) is moved onto the nearest screen. The frame is stored in the app settings as the JSON array `[x, y, width, height]`, in the system's frame: points, origin at the top-left of the main display.


[](#api)

### The app in the menu bar

A player, a sync tool: the window closes, the app goes on. The close button and ⌘W hide the window, the app leaves the Dock while it is hidden, and a menu bar item is the way back.

```ts
import { CatalystStatusItem, quitApp, setCloseHidesWindow, showWindow } from '@nativescript-community/ui-catalyst';

const item = new CatalystStatusItem({
    symbol: 'music.note', // an SF Symbol, drawn as a template image
    tooltip: 'My player',
    items: [{ id: 'title', title: 'Nothing playing', enabled: false }, { id: 'play', title: 'Play' }, { separator: true }, { id: 'show', title: 'Show' }, { id: 'quit', title: 'Quit' }],
    onSelect: (id) => (id === 'show' ? showWindow() : id === 'quit' ? quitApp() : play())
});
setCloseHidesWindow(true);

// the state changes: replace the menu
item.setItems([...]);
```

Launching the app again (Finder, Spotlight) while the window is hidden shows it. None of this does anything outside Mac Catalyst.

## API

### `Catalyst`

| Member | |
| --- | --- |
| `Catalyst.attach(view, options?)` | attaches to `view`, returns the `Catalyst` |
| `on(event, callback, thisArg?)` | returns a function that stops listening |
| `off(event, callback?, thisArg?)` | without a callback, removes every listener of the event |
| `detach()` | removes the native input and every listener |
| `active` | the native input is installed (Mac Catalyst, native view exists) |
| `modifiers` | `{ shift, alt, ctrl, cmd, capsLock }` held now |

### Options

| Option | Default | |
| --- | --- | --- |
| `dragKeys` | `['alt']` | the keys (`'shift' \| 'alt' \| 'ctrl' \| 'cmd'`) that must all be held for a left-drag to be a `modifierDrag`; a drag without them is never reported |
| `consumeSecondary` | `true` | a view with a `secondaryClick` or `secondaryDrag` listener takes the right-button presses landing on it (UIKit's context menu no longer opens) |

### Events

Every event has `view`, `point` (in the view), `modifiers` (`{ shift, alt, ctrl, cmd, capsLock }`), plus:

| Event | Fields |
| --- | --- |
| `scroll` | `phase`, `deltaX`, `deltaY` (points since the last event; `began` and `ended` carry 0), `precise`, `inertia`. `point` is where the cursor was when the scroll began |
| `pinch` | `phase`, `scale` (since `began`), `scaleDelta` (since the last event, 1 is no change) |
| `rotate` | `phase`, `rotation` (since `began`), `rotationDelta` (radians, clockwise positive) |
| `click`, `doubleClick` | `clickCount`. A double click is a `click`, then a `doubleClick` |
| `secondaryClick` | the right button pressed and released without moving more than 3 points |
| `secondaryDrag`, `modifierDrag` | `phase`, `startPoint`, `delta` (the move since the last event; the first one since `startPoint`) |
| `hover` | `phase`: `began` (enter), `changed` (move), `ended` (leave) |
| `modifiersChange` | `modifiers` only, it is the keyboard of the app |

`phase` is `'began' | 'changed' | 'ended'`.

### Window functions

| Function | |
| --- | --- |
| `isCatalyst` | `true` on Mac Catalyst |
| `configureWindow(options?)` | the automatic window, returns a function that stops it |
| `saveWindowFrame(key?)`, `restoreWindowFrame(key?)`, `clearWindowFrame(key?)` | persisted frame under `key` (default `'ui-catalyst.windowFrame'`) |
| `getWindowFrame()`, `setWindowFrame(rect)` | the frame now (`{ x, y, width, height }` or `null`); `setWindowFrame` makes the frame safe first |
| `setWindowSizeLimits({ minSize, maxSize })` | what the user can resize the window to |

`configureWindow` options: `key`, `restore` (default true), `autoSave` (default true, saves 0.5 s after the last move or resize: a quit is not reported to the app), `startSize` (size of the first launch, when no frame is saved), `minSize`, `maxSize`.


[](#how-it-works)

### App functions

| Function | |
| --- | --- |
| `new CatalystStatusItem({ symbol, tooltip?, items, onSelect })` | an item of the menu bar; `setItems(items)` replaces its menu, `remove()` takes it away. An item is `{ id, title, enabled?, checked? }` or `{ separator: true }` |
| `setCloseHidesWindow(hides)` | the close button and ⌘W hide the window, and the app leaves the Dock while it is hidden |
| `showWindow()`, `hideWindow()`, `isWindowHidden()` | the window, and the Dock icon with it |
| `quitApp()` | quits |

## How it works

Wheel and trackpad scroll are pan gesture recognizers of the view restricted to scroll events (`allowedScrollTypesMask`), pinch, rotation, hover and clicks are the matching UIKit recognizers (clicks with `buttonMaskRequired` primary and `cancelsTouchesInView` off, so the view's own taps and pans keep working). UIKit gives gesture recognizers no right-button drags (a right click is a context menu request on mouse down), so the secondary button is read from AppKit's events with a local event monitor, and the presses landing on the view are consumed. The coasting of a trackpad scroll and the modifier keys come from AppKit's events too (UIKit does not tell them). The window uses `UIWindowScene`'s `effectiveGeometry`, `sizeRestrictions` and `UIWindowSceneGeometryPreferencesMac`; the guard reads the screens' visible frames.


[](#building-from-source)

## Building from source

```
yarn
yarn build
```

The Objective-C part is compiled by the NativeScript CLI with the app.


[](#license)

## License

Apache-2.0


[](#demos-and-development)

## Demos and Development


### Repo Setup

The repo uses submodules. If you did not clone with ` --recursive` then you need to call
```
git submodule update --init
```

The package manager used to install and link dependencies must be `pnpm` or `yarn`. `npm` wont work.

To develop and test:
if you use `yarn` then run `yarn`
if you use `pnpm` then run `pnpm i`

**Interactive Menu:**

To start the interactive menu, run `npm start` (or `yarn start` or `pnpm start`). This will list all of the commonly used scripts.

### Build

```bash
npm run build.all
```
WARNING: it seems `yarn build.all` wont always work (not finding binaries in `node_modules/.bin`) which is why the doc explicitly uses `npm run`

### Demos

```bash
npm run demo.[ng|react|svelte|vue].[ios|android]

npm run demo.svelte.ios # Example
```

Demo setup is a bit special in the sense that if you want to modify/add demos you dont work directly in `demo-[ng|react|svelte|vue]`
Instead you work in `demo-snippets/[ng|react|svelte|vue]`
You can start from the `install.ts` of each flavor to see how to register new demos 


[](#contributing)

## Contributing

### Update repo 

You can update the repo files quite easily

First update the submodules

```bash
npm run update
```

Then commit the changes
Then update common files

```bash
npm run sync
```
Then you can run `yarn|pnpm`, commit changed files if any

### Update readme 
```bash
npm run readme
```

### Update doc 
```bash
npm run doc
```

### Publish

The publishing is completely handled by `lerna` (you can add `-- --bump major` to force a major release)
Simply run 
```shell
npm run publish
```

### modifying submodules

The repo uses https:// for submodules which means you won't be able to push directly into the submodules.
One easy solution is t modify `~/.gitconfig` and add
```
[url "ssh://git@github.com/"]
	pushInsteadOf = https://github.com/
```

[](#questions)

## Questions

If you have any questions/issues/comments please feel free to create an issue or start a conversation in the [NativeScript Community Discord](https://nativescript.org/discord).