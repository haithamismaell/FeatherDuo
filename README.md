# Feather Duo

A custom standalone edition of [Feather](https://github.com/claration/Feather) engineered natively for **Apple's iPhone Duo** (5.4″ outer display & 7.6″ unfolded inner display), built against the **iOS 27.2 SDK**.

## Features & Changes Over Upstream Feather

- **Native iPhone Duo & iOS 27.2 SDK Support**
  - Compiled against **iOS 27.2 SDK** for full edge-to-edge rendering on both the 5.4″ outer screen and 7.6″ unfolded inner display (no compatibility letterboxing).
  - Unlocked all iPhone orientations (`Portrait`, `LandscapeLeft`, `LandscapeRight`) and enabled multi-scene Split View multitasking (`UIApplicationSupportsMultipleScenes`, `UIRequiresFullScreen = false`).
  - Native iOS 27.1+ vertical toolbar & tab bar ergonomics (`.toolbarVerticalBehavior`, configurable `.toolbarVerticalCompressionBehavior`, and icon + title bar items).
  - Live fold & posture detection using iOS 27.1 `onHingeChange` (`DeviceHinge.Status` & angle) with hinge-aware center gutters.
  - Liquid Glass & Concentric corner surfaces (`ConcentricRectangle`, `.glassEffect()`), floating Liquid Glass download pill, and optional Liquid Glass app icons.
- **Adaptive Dual-Screen Studios (5.4″ Outer ↔ 7.6″ Unfolded)**
  - **Library Split View + Live App Inspector** with quick Sign/Re-sign, Install, Export IPA, Open in Files, certificate status, and package details.
  - **Two-Pane Signing Studio** separating App Identity & Certificate from Tweaks, Dylibs, Frameworks, Entitlements, and Properties with a floating Liquid Glass **Start Signing** bar.
  - **Split Sources & Settings** plus a **Duo Display & Style** screen with live hardware telemetry.
- **Fixes & Quality-of-Life**
  - **Fixed iPhone Duo File Picker blank-screen / crash bug** by replacing SwiftUI `.sheet`-embedded `UIDocumentPickerViewController` with a direct native modal presenter (`DuoDocumentPickerPresenter`) and concrete system UTType fallbacks.
  - **Fixed localhost install & home-bar return UI glitch** with a direct native modal `DuoSafariPresenter` and `.navigationBarDrawer(displayMode: .always)` search placement.
  - **Configurable Launch Page** (defaults to **Library**; switchable between Library / Sources / Settings in Settings).
  - **Granular Library Bulk Selection** in Edit mode: **Select All**, **Select All Signed**, **Select All Imported**, and **Deselect All**.
  - **Standalone Edition:** Bundle ID `com.personal.FeatherDuo` (installs alongside stock Feather) and custom dual-blade Liquid Glass app icon.

## Building from Source

Requires **Xcode 27.2+** (iOS 27.2 SDK) and `jq`:

```bash
git clone --recurse-submodules https://github.com/haithamismaell/FeatherDuo.git
cd FeatherDuo
make iphoneos
```

The unsigned/ad-hoc sideloadable IPA is output to `packages/FeatherDuo.ipa`.

## Credits & License

- **Feather Duo Edition:** [Haitham Ismael](https://haithamismael.com)
- **Original Feather:** [claration/Feather](https://github.com/claration/Feather) (claration, Nyasami, llsc12)

Licensed under the **GNU General Public License v3.0** — see [LICENSE](LICENSE).
