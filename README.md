# Meta Screen

A lightweight macOS menu bar app for capturing a region of the screen, annotating it, and then copying, saving, or pinning the result.

## Features
- Menu bar capture flow with an overlay selection UI
- Freehand drawing and text annotations on the selection
- Copy to clipboard (PNG + TIFF), save to Downloads, or pin a floating window
- Hotkey: Command + Shift + 2

## Requirements
- macOS 12.3+ (ScreenCaptureKit)
- Xcode 15+ recommended

## Getting Started
1. Open `meta-screen.xcodeproj` in Xcode.
2. Build and run the `meta-screen` target.
3. Grant Screen Recording permission when prompted.

## Usage
- Click the menu bar icon to start a capture, or use the hotkey.
- Draw or add text on the selection.
- Use the overlay actions to copy, save, or pin.

## Project Structure
```
meta-screen/
  App/                 App entry point and lifecycle
  Controllers/         Capture flow and menu bar orchestration
  Managers/            Overlay and related managers
  Models/              Shared state and storage
  Utilities/           Helpers and performance utilities
  Views/               SwiftUI and AppKit views
  Resources/           Asset catalogs
  Scripts/             Local helper scripts
meta-screenTests/      Unit and stress tests
meta-screen.xcodeproj/ Xcode project
README.md
```

## Scripts
- `meta-screen/Scripts/diagnose.sh`: quick local diagnostics

## Tests
Run from Xcode Test action, or via CLI:
```
 xcodebuild test -project meta-screen.xcodeproj -scheme meta-screen
```
