# Dayglass

**Mac display controls for video editors.** Pick your timeline frame rate, preview a matching refresh rate, and switch from a bright studio to a dim reading setup without leaving the menu bar for everyday adjustments.

[Build on Apple silicon](#build-and-run) · [Keyboard shortcuts](#keyboard-shortcuts) · [How Blood fits in](#built-with-blood) · [Limitations](#display-support)

![Dayglass overview showing the brightness slider, picture controls, resolution, video frame rates, reference presets, scenes and schedule](docs/overview.png)

## Try it on a timeline

Open **Modes** and find **Match video**. If your timeline runs at 24 fps and your Mac offers a compatible 48 Hz mode, select **24**. Each video frame now has two display refreshes. Dayglass keeps the resolution, scaling and bit depth fixed. You have 15 seconds to keep the change before it reverts.

On the MacBook Pro shown below, 23.976 fps maps to 47.95 Hz, 25 fps to 50 Hz, and 29.97 fps to 59.94 Hz. Dayglass checks the modes your display actually offers. It treats ProMotion as adaptive and leaves out frame rates without a suitable fixed mode. You choose the timeline rate manually.

![The Modes browser showing the available fps-to-Hz pairs, HiDPI choices and default resolution](docs/modes.png)

## Why I switched from BetterDisplay

For my editing workflow, the useful part is having frame-rate matching, reference presets and my most-used picture controls on one screen. I can preview a new mode, switch scenes, then close the dashboard and keep working. The menu bar process stays available while the dashboard process exits and releases its memory.

[BetterDisplay](https://github.com/waydabber/BetterDisplay) covers more hardware configurations. If you need virtual displays, custom resolutions, EDID overrides, above-system XDR brightness or DDC/CI monitor controls, keep that in mind before switching. Dayglass runs independently. Avoid running two utilities that adjust the same display’s colors at once.

## Build and run

Dayglass 3.1 targets **macOS 15 or later on Apple silicon**. Install the Xcode Command Line Tools with Swift 6 and the [Blood toolchain](https://github.com/anomalyco/blood#get-started). The project pins Blood 0.0.25. The build uses the installed compiler and produces a locally signed app.

```sh
git clone https://github.com/adi-1108/Dayglass.git
cd Dayglass
blood toolchain install 0.0.25
./build.sh
open build/Dayglass.app
```

To keep it, drag `build/Dayglass.app` into Applications. If the compiler is in a custom location, set `BLOOD_BIN` to its executable path before building.

**Menu bar only** · Quit any running instance, then launch with `open -a Dayglass --args --menu-only`. Click the sunrise icon for brightness, extra dim, contrast, filters, scenes and undo. Choose **Open Dayglass** for the full grid. The build does not register a login item. To start in the menu bar at sign-in, use a per-user LaunchAgent with the installed executable path and `--menu-only` as its two program arguments, `RunAtLoad` enabled and session type `Aqua`.

## Set up your desk

- **Picture** adjusts hardware brightness and automatic brightness where available. Other displays can use software dimming. The nits reading is the last physical brightness reported by macOS, before software dimming.
- **Reset filters** clears extra dim, contrast, inversion and bypass together. Brightness and automatic adjustment stay unchanged. Use **Undo** to restore the previous settings.
- **Scenes** includes Daylight, Studio, Reading and Night. Choose **Save current** to capture supported brightness, extra dim and contrast levels. Pin a custom scene to both the dashboard and menu. Linking displays applies compatible controls to each connected screen.
- **Schedule** targets one display by UUID. Pick a routine, edit its local time and weekdays, then save. The menu process needs to be running and the display connected. Missed changes during sleep, disconnection or a preview are skipped.
- **Modes** lets you star favorites, search sizes and preview reference presets. **Larger text** and **More space** keep refresh rate, scaling type and bit depth unchanged.

![Four illustrated scenes with brightness, contrast, Schedule and Apply controls](docs/scenes.png)

## Keyboard shortcuts

With the dashboard focused, use the following shortcuts.

| Keys | Action |
| --- | --- |
| ⌘1 to ⌘4 | Apply Daylight, Studio, Reading or Night |
| ⌥⌘1 to ⌥⌘4 | Open Overview, Modes, Scenes or Schedule |
| ⌘[ / ⌘] | Decrease or increase brightness by five points |
| ← / → | Fine-tune the focused slider |
| ⌘Z | Undo a picture change |
| ⌘R | Refresh display information |
| ⌘0 | Return to Overview |
| ⌘W / ⌘Q | Close the dashboard / quit Dayglass |

## Built with Blood

[Blood](https://blood-lang.org) compiles into a static library linked into the native SwiftUI and AppKit app. Follow a control from the [Swift bridge](Mac/Engine.swift) to the [numeric change planner](Core/fast_plan.blood), or read the [frame-rate matcher](Core/cadence.blood), [RGB transform](Core/tone.blood) and [weekly scheduler](Core/calendar.blood).

The menu process owns display changes and scheduled actions. It communicates with the dashboard through private pipes. It needs no network service, account, Accessibility permission, screen recording permission or display driver. Scenes, schedules and favorites live in `~/Library/Application Support/Dayglass/Library.json`.

## Display support

Hardware brightness, automatic adjustment, nits and XDR presets depend on private Apple interfaces that may change with macOS updates. Software adjustments use [Core Graphics transfer tables](https://developer.apple.com/documentation/coregraphics/cgsetdisplaytransferbytable(_:_:_:_:_:)). **Bypass filters** suspends them. On normal quit Dayglass restores only tables it still owns.

Confirmed [display modes](https://developer.apple.com/documentation/coregraphics/cgdisplaysetdisplaymode(_:_:_:)) last while the menu process runs. Reference presets may persist after quitting. If you disconnect a display during a preview, reconnect it and select **Revert**. You can also recover through **System Settings → Displays**.

## Development checks

After building, run the Blood unit tests and the simulated display checks from the repository root.

```sh
(cd Core && blood check && blood lint && blood test)
xcrun swift-format lint --strict -r Mac Tests Tools
bash Tools/check-integration.sh
build/Integration --safety
build/Integration --compact
build/Integration --overview
build/Integration --companion
bash Tools/check-integration.sh --session
build/Integration --lifecycle
bash Tools/check-fast-plan.sh
```

The following diagnostics read local display metadata, skip personal schedules and send no display-setting commands. The capture uses the app’s own views. The memory check measures physical footprint in MiB and reports the dashboard separately. Startup graphics allocations can affect the reading.

```sh
build/Dayglass.app/Contents/MacOS/Dayglass --capture build/Screenshots
swiftc -parse-as-library -warnings-as-errors -module-cache-path build/Modules Tests/Artwork.swift -o build/ArtworkCheck
build/ArtworkCheck build/Screenshots
build/Dayglass.app/Contents/MacOS/Dayglass --memory-check
```

For an optional comparison of the numeric planner with the JSON implementation, run `bash Tools/check-fast-plan.sh --time`. It measures planning only and excludes UI rendering and hardware response.
