# POCKET — Xcode Project & GitHub Actions Setup

This guide explains how Pocket generates its native Xcode project from `project.yml`, runs unit tests on macOS or GitHub Actions without storing binary `.xcodeproj` merge conflicts in Git, and documents current Windows development boundaries.

---

## 1. How `Pocket.xcodeproj` Is Generated

Pocket uses **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** with [project.yml](project.yml) as the single declarative source of truth:

- **App target (`Pocket`):** Compiles all `74` Swift source files under `Pocket/`, sets minimum deployment target to **iOS 17.0** (required by `SwiftData` and `Observation`), uses **Swift 5.9**, generates `Info.plist` cleanly via `GENERATE_INFOPLIST_FILE`, and links Apple SDK frameworks (`SwiftUI`, `SwiftData`, `Charts`, `UserNotifications`, `UniformTypeIdentifiers`).
- **Unit test target (`PocketTests`):** Compiles all `16` test files under `PocketTests/` hosted by `Pocket.app` (`@testable import Pocket`).
- **Shared scheme (`Pocket`):** Configured for both app builds and `PocketTests` execution.
- **No Team ID / Unsigned Simulator CI:** No Apple Developer Team ID is hardcoded. Simulator builds (`[sdk=iphonesimulator*]`) disable code signing cleanly while preserving standard Xcode signing behavior if configured later for a physical device.

---

## 2. Opening & Running Pocket on a Mac

1. **Install XcodeGen** (if not installed):
   ```bash
   brew install xcodegen
   ```
2. **Generate the Xcode project** from the repository root:
   ```bash
   xcodegen generate --spec project.yml
   ```
3. **Open in Xcode:**
   ```bash
   open Pocket.xcodeproj
   ```
4. **Build & Run in iOS Simulator:**
   - Select the **Pocket** scheme and any **iOS 17+** iPhone Simulator (e.g., iPhone 16).
   - Press **`Cmd + R`** to build and launch.

---

## 3. Running the Unit Test Suite (`PocketTests`)

### Inside Xcode
- Select the **Pocket** scheme and an iPhone Simulator, then press **`Cmd + U`**.

### From macOS Terminal (`xcodebuild`)
```bash
xcodebuild test \
  -project Pocket.xcodeproj \
  -scheme Pocket \
  -configuration Debug \
  -destination "platform=iOS Simulator,name=iPhone 16,OS=latest" \
  CODE_SIGNING_ALLOWED=NO
```

*(All `16` test files in `PocketTests/` run against in-memory SwiftData containers via `PocketModelContainer.makeInMemory()` and isolated `UserDefaults` suites / mock notification dispatchers.)*

---

## 4. Running CI from GitHub Actions

GitHub Actions is configured in [.github/workflows/ios-ci.yml](.github/workflows/ios-ci.yml).

- **Automatic triggers:** Runs on every `push` to `main` and every `pull_request` targeting `main`.
- **Manual trigger:** Open the **Actions** tab on GitHub -> **Pocket iOS CI** -> **Run workflow**.
- **What CI executes on `macos-15`:**
  1. Installs `xcodegen` via Homebrew and generates `Pocket.xcodeproj` from `project.yml`.
  2. Prints `xcodebuild -version` and `xcodebuild -list` schemes/targets.
  3. Automatically locates an available iPhone Simulator UDID via `xcrun simctl list devices available -j`.
  4. Runs an unsigned simulator build (`xcodebuild build ... CODE_SIGNING_ALLOWED=NO`).
  5. Executes all tests in `PocketTests` (`xcodebuild test ... -only-testing:PocketTests`).

---

## 5. Known Windows Limitations

- All Swift application source files, unit tests, `project.yml`, and CI workflows in this workspace were authored on **Windows**.
- Windows has no Xcode, iOS SDK, `xcodegen`, or `XCTest` runner. Consequently, **Xcode project generation (`xcodegen generate`), Swift compiler type-checking, UI rendering, and XCTest execution have NOT been verified locally yet** — only static syntax/delimiter/architecture audits ran on Windows.

---

## 6. What Still Requires a Mac or Physical iPhone

- **First macOS Xcode / CI compilation pass:** Verifying zero compiler diagnostics across all `90` Swift files against the active Xcode 16 / iOS 17+ SDK.
- **Physical device & OS permission behavior:** Real `UNUserNotificationCenter` notification delivery, lock-screen alert presentation, `.fileExporter` system Files sheet persistence, and Apple Developer signing (`DEVELOPMENT_TEAM`) when deploying to a physical iPhone/iPad.
- **Interactive UI & Accessibility testing:** Manual VoiceOver traversal, Dynamic Type scaling up to `AX5`, Light/Dark visual inspection, and UI automation tests if `PocketUITests/` targets are added later.
