<p align="center"><img src="docs/icon.png" width="128" alt="EdPrintScreen icon"></p>

# EdPrintScreen

A lightweight macOS menu bar app for taking screenshots. Press a shortcut, drag over an area, draw on it if you like, then copy, save, print or share it.

## Features

- **Global shortcut**: ⇧⌘9 by default, and you can change it
- **All displays at once**: every connected screen is frozen, so you can select on any of them
- **Adjustable selection**: move it, resize it with the handles, or nudge it with the arrow keys
- **Drawing tools**: pen, line, arrow, rectangle, ellipse, marker and text, in any colour, with undo and redo
- **Mosaic**: drag a rectangle or ellipse to pixelate what is under it
- **Output**: copy, save as PNG or JPEG, print, share, or search Google Images
- **Full Retina resolution**, with an option to downscale to 1×
- **Launch at login** option

## Requirements

| | Supported |
|---|---|
| macOS | 15.0 (Sequoia) or later |
| Mac | Apple silicon (M1 or later) |
| Intel Mac | Not supported |
| Permission | Screen Recording |

The default build is tuned for **M5**. On an older Apple silicon Mac, use the M1 build command below, which runs on every Apple silicon Mac.

## Download

Get the latest version from the [Releases page](https://github.com/lwkoon/EdPrintScreen/releases/latest). Choose the **AppleSilicon** zip for any Apple silicon Mac, or the **M5** zip for an M5 Mac. Unzip it and move **EdPrintScreen** to Applications.

The app is not notarized by Apple, so macOS blocks it the first time. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

## Build from source

You need Apple's Command Line Tools (`xcode-select --install`) with the macOS 15 SDK or later.

```sh
git clone https://github.com/lwkoon/EdPrintScreen.git
cd EdPrintScreen

# Any Apple silicon Mac
TARGET_CPU=apple-m1 ./build.sh install

# M5 only
./build.sh install
```

This puts `EdPrintScreen.app` in `/Applications`. Leave out `install` to build into `build/` only. If your compiler doesn't recognise `apple-m5`, use the M1 command.

## First launch

1. Open **EdPrintScreen** from Applications. A viewfinder icon appears in the menu bar; there is no Dock icon.
2. When macOS asks, allow it under **System Settings → Privacy & Security → Screen & System Audio Recording**.
3. Quit and reopen EdPrintScreen.

The app is ad-hoc signed, so macOS may treat a rebuilt copy as a new app and stop honouring the permission. If that happens, reset it and allow it again:

```sh
tccutil reset ScreenCapture com.eddie.printscreen
```

## Using it

1. Press **⇧⌘9**, or choose **Take Screenshot** from the menu bar icon.
2. Drag over the area you want. Its size in pixels is shown beside it.
3. Pick a drawing tool if you want to mark it up. Click the tool again to go back to moving the selection.
4. Choose an action from the toolbar, or use the keyboard.

| Key or action | What it does |
|---|---|
| Return or ⌘C | Copy and close |
| ⌘S | Save as PNG or JPEG |
| ⌘P | Print |
| ⌘A | Select the whole display |
| ⌘Z / ⇧⌘Z | Undo / redo a drawing |
| Arrow keys | Move the selection by 1 point (10 with Shift) |
| Shift while drawing | Snap lines to 45°, or make squares and circles (mosaic too) |
| Scroll with a tool selected | Change line thickness, mosaic block size or text size |
| Esc, ⌘W or right-click | Cancel (while typing text, Esc finishes the text) |

**Search Google Images** copies the picture and opens Google Images in your browser, where you paste it with ⌘V.

### Settings

Open **Settings…** from the menu bar icon to change the shortcut, downscale Retina screenshots to 1×, or launch at login. A shortcut needs ⌘, ⌥ or ⌃, unless it is a function key. The Print Screen key on a PC keyboard acts as F13 on a Mac, so you can use that too.

## How it works on macOS

EdPrintScreen is written in Swift with AppKit and has no third-party dependencies.

1. **Shortcut**: registered with the Carbon hotkey API, which works system-wide without Accessibility permission.
2. **Capture**: ScreenCaptureKit takes a still image of every display at its native pixel resolution, without the pointer.
3. **Overlay**: a borderless window on each display shows that still image, dimmed outside your selection. You are working on a frozen picture, so things moving on screen don't affect it.
4. **Drawing**: drawings are kept separate from the picture until you export, which is why you can undo them.
5. **Export**: the selected area is cropped from the full-resolution image and the drawings are added to it, in sRGB.

### Privacy

EdPrintScreen makes no network requests of its own and has no analytics. Screenshots stay in memory until you choose an action. Sharing writes a temporary PNG for the service you pick.

## Tests

```sh
./test.sh
```

This briefly shows the overlay on your displays while it runs.
