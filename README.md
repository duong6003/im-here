# imin (I'm here)

[![iOS CI](https://github.com/duong6003/im-here/actions/workflows/ios.yml/badge.svg?branch=master)](https://github.com/duong6003/im-here/actions/workflows/ios.yml)
[![Android CI](https://github.com/duong6003/im-here/actions/workflows/android.yml/badge.svg?branch=master)](https://github.com/duong6003/im-here/actions/workflows/android.yml)

imin is a personal selfie check-in app for keeping track of when you start and finish your workday. Your attendance records and captures are stored on your device. The app has a Vietnamese interface and works offline without an account.

## Screenshots

All screenshots show demo data.

| iOS Today | iOS History | iOS Settings |
| --- | --- | --- |
| ![Today in daylight with a check-in card](docs/screenshots/tab0.png) | ![Monthly attendance history with demo selfies](docs/screenshots/tab1.png) | ![Settings with sky and companion choices](docs/screenshots/tab2.png) |

| iOS Today at night | iOS selfie camera | Android History |
| --- | --- | --- |
| ![Today with the night sky](docs/screenshots/today-night.png) | ![Selfie camera with a simulated preview](docs/screenshots/capture.png) | ![Android monthly history with demo selfies](docs/screenshots/android-history.png) |

## Features and platform status

- **iOS** — Selfie check-in and check-out with photos or clips up to five seconds, with optional microphone audio. Browse a calendar of entries, view monthly summaries, and see streaks and days with a missing check-in or check-out. Set workdays, hours, and local reminders with optional repeats. Choose a live sky and a companion, manage photo and video retention, export or restore a `.iminbackup`, and view today's status in Home Screen and Lock Screen widgets.
- **Android** — The native Kotlin and Jetpack Compose app supports photo and video capture with CameraX, optional microphone audio, capture review, calendar history, streaks, work schedules, reminders, backup and restore, a Today widget, skies, and companions.

## Build and test

### iOS

Use a Mac with Xcode 26.1 or later and an installed iPhone simulator. The app's deployment target is iOS 18.0. The newer SDK provides AlarmKit, which the app uses on iOS 26.1 and later.

Open `ios/ImHere.xcworkspace`, select the `ImHere` scheme and an iPhone simulator, then run or test from Xcode. The equivalent commands from the repo root are below. Replace `iPhone 17` with an available device from `xcrun simctl list devices available` if needed.

```sh
destination='platform=iOS Simulator,name=iPhone 17,OS=latest'
xcodebuild -workspace ios/ImHere.xcworkspace -scheme ImHere \
  -destination "$destination" CODE_SIGNING_ALLOWED=NO build
xcodebuild -workspace ios/ImHere.xcworkspace -scheme ImHere \
  -destination "$destination" -skip-testing:ImHereUITests CODE_SIGNING_ALLOWED=NO test
```

For the full suite, including the XCUITest accessibility audit, run **Product → Test** in Xcode or omit `-skip-testing:ImHereUITests`. GitHub Actions runs the Swift Testing suite and leaves the accessibility audit for local runs.

#### iOS demo arguments

Add these arguments under **Edit Scheme → Run → Arguments Passed On Launch** in a Debug build. For example, `-demoData YES -skyHour 21 -tab 0 -demoToday in` opens Today after a demo check-in with the night sky when the sky mode is automatic.

| Argument | Effect |
| --- | --- |
| `-demoData YES` | Loads sample attendance and media in a separate temporary store. |
| `-skyHour N` | Sets the app clock to hour `N` (0–23) for clock-driven UI, including the automatic sky. |
| `-tab N` | Starts on Today (0), History (1), or Settings (2). |
| `-demoToday in\|out` | Starts the demo day checked in (`in`) or checked out (`out`). Omit it to start without a check-in. |
| `-demoVideo YES` | Adds simulated video clips when demo data is enabled. |

### Android

Use JDK 17 and the Android SDK with **Android 17.0 (API 37)** and **Build Tools 36.0.0**. The minimum supported device version is **Android 8.0 (API 26)**. Open `android/` in Android Studio, or set `ANDROID_HOME` to your SDK directory and run from the repo root.

```sh
cd android
./gradlew :core:test :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

The debug APK is written to `android/app/build/outputs/apk/debug/app-debug.apk` relative to the repo root. Android CI uploads it as a build artifact. Pushing a `v*` tag also attaches the APK to the corresponding GitHub Release.

## Repository layout

- [`ios/`](ios) contains the Xcode workspace, local Swift package with app features and unit tests, WidgetKit extension, and UI test target.
- [`android/`](android) contains the Compose app in `app/` and Kotlin business rules and tests in `core/`.
- Swift and Kotlin tests both read [`shared/test-cases.json`](shared/test-cases.json) to check the same attendance and streak rules, Today states, and reminder planning. Android tests reminder planning in its core module.
- [`docs/`](docs) contains the [Android port plan](docs/android/PLAN.md), [backlog](docs/BACKLOG.md), and screenshots. The [design spec](DESIGN.md) is in Vietnamese.

## Privacy

The app stores attendance data, photos, and videos locally. There is no app server, analytics, or account system. On iOS you can export a manual backup and choose where to keep it. See [Privacy](PRIVACY.md) for permissions, sharing, and backups.

## License

The project is available under the [MIT License](LICENSE). See [Third-party notices](THIRD_PARTY_NOTICES.md) for dependency and asset licenses and the [changelog](CHANGELOG.md) for release history.

## Tiếng Việt

imin là ứng dụng chấm công cá nhân bằng selfie khi đến và ra về. Dữ liệu lưu trên thiết bị, không cần tài khoản. Cả hai bản iOS và Android hỗ trợ ảnh và video ngắn, nhắc giờ, widget và sao lưu thủ công. Mic mặc định tắt mỗi lần mở camera. Bạn có thể bật mic trước khi quay.
