# Changelog

All notable changes to imin are documented here. This project follows [Keep a Changelog](https://keepachangelog.com/en/2.0.0/) and [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- iOS front, rear, and supported dual-camera capture, with movable PiP, separate photos for both cameras, and one composite JPEG when sharing a dual capture.
- Show dual-camera photos and rear-only days in Today, the film strip, History, and day details. Include secondary photos in v1 backups, compact storage, and automatic cleanup.

- Android front, rear, and dual-camera photos, with CameraX concurrent capture or a sequential fallback, movable PiP, rear-only badges, composite sharing, and iOS-compatible dual-camera backups.
- Android check-in and check-out reminders with repeat alarms, permission controls, and rescheduling after reboot or clock changes.
- Android backup and restore with iOS-compatible `.iminbackup` files for attendance, photos, video clips and their cover photos, and settings.
- Android Today home-screen widget with streaks, attendance status, and shortcuts to Today or the camera.
- Record, review, and share muted Android check-in and check-out videos up to five seconds. Show video badges in history and the film strip, and delete videos alongside expired photos.
- Show and dismiss the Android Today care prompt for the most recent workday.
- Add the fingerprint sunrise adaptive icon on Android, including themed icon support.
- Optional microphone audio for check-in and check-out videos on iOS and Android. The microphone starts off for each camera opening. Review and saved-video playback start muted and offer a sound control when the clip has audio.
- Record both cameras into one picture-in-picture clip on supported devices, using the primary camera and inset position selected before recording. Android devices with sequential-only photo capture can record from the front camera.
- Add a medium iOS Home Screen widget and a wide Android layout for the Today widget. Both now show sky artwork, streak flame states, and workday progress.

### Changed

- Reopen the iOS and Android cameras in the last selected front, rear, or dual mode when available.
- In Android's sequential dual mode, capture with the camera already streaming first to avoid an extra switch when the rear camera is primary.
- Reuse just-captured images for Android's review instead of reopening JPEG drafts. Limit iOS thumbnail cache memory and reuse the best streak calculation throughout the day.
- Build iOS history off the UI thread, reuse the oldest attendance date across months, and limit disk thumbnail decoding to two concurrent jobs.
- Encode iOS capture JPEGs before committing them, scan the media directory once for retention, and preserve files still referenced by a retained day.
- Share Android widget data across instances and schedule widget refreshes separately from reminder delivery. Reuse pending iOS notification requests when their contents and schedule match.
- Animate the glass selection across Android's three tabs and transition the page content without losing each tab's state. Use fades and a stationary selection change when Reduce Motion is on.
- Remove the duplicate work-start shortcut from Today on iOS and Android. Edit work hours in Settings.

### Fixed

- Refresh iOS photo cards when the first saved thumbnail becomes available during the same app session.
- Start iOS dual-camera clips after both feeds deliver consecutive frames, avoiding the startup freeze from an isolated inset frame.
- Prepare both iOS video outputs when the dual viewfinder opens on supported devices, avoiding a capture session rebuild when starting a silent recording.

## [0.1.0] - 2026-12-11

### Added

- Native iOS app with selfie check-in and check-out, calendar history, monthly summaries, work schedules, streaks, and accessibility support.
- Custom iOS camera with capture review, photos, and muted videos up to five seconds. Added lightweight media storage and automatic deletion of older captures.
- Time-based skies, selectable companions, and a Today widget for the iOS Home Screen and Lock Screen.
- Local iOS reminders for check-in and check-out with configurable repeats and optional AlarmKit alarms for repeats on iOS 26.1 or later.
- Manual iOS backup and restore using `.iminbackup` files.
- Native Android port with Kotlin business rules, Compose screens, CameraX photo capture and review, calendar history, settings, and local storage.
- Shared test cases run by Swift and Kotlin for streaks, Today states, reminder planning, and incomplete attendance.

### Changed

- Replaced the Expo prototype with native apps and introduced the **imin** name and fingerprint sunrise icon on iOS.
- Show a half-filled streak flame when the latest attended day in the streak is missing a check-in or check-out. Mark incomplete days in the film strip, history, day details, and monthly summary on both platforms.
- Updated the Android UI with check-in and check-out transitions, TalkBack grouping, larger touch targets, and improved history and thumbnail performance.

### Fixed

- Fixed the iOS camera preview on physical devices by letting AVFoundation manage the preview connection and limiting automatic restarts after failures.
- Serialized Android store writes, handled corrupt records and orphaned files, and made the capture flow recover after rotation or process recreation.

### Known limitations

- Android lacks scheduled reminders, backup and restore, video capture and playback, and widgets.
- AlarmKit delivery has yet to be verified on a physical iPhone.
- Automatic overtime calculation and overnight shifts are in the [backlog](docs/BACKLOG.md). Check-out after midnight currently cannot finish the previous day's entry.

[Unreleased]: https://github.com/duong6003/im-here/compare/v0.1.0...master
[0.1.0]: https://github.com/duong6003/im-here/releases/tag/v0.1.0
