# Privacy

imin stores attendance dates and times, work schedules, settings, and captured media on your device. Both apps can work offline. There is no app server, account, analytics, or app-managed cloud sync.

On iOS, the app and its widget share attendance data through an on-device App Group. Photos and videos stay in the app's own storage. On Android, records and photos stay in app-private storage, and the manifest sets `android:allowBackup="false"`.

## Permissions

| Permission | How imin uses it |
| --- | --- |
| Camera (iOS and Android) | Capture selfies and short videos for check-in and check-out. |
| Microphone (iOS and Android) | Record sound with a video only when you enable the mic in the camera. The mic starts off each time you open the camera. |
| Notifications (iOS) | Schedule local check-in and check-out reminders and their repeats through iOS. |
| Notifications (Android) | The manifest declares `POST_NOTIFICATIONS`. The current Android app does not schedule reminders or request notification access. |
| AlarmKit (iOS 26.1 or later) | If you enable the alarm option and authorize it, repeat reminders can use system alarms. |
| Add to Photos (iOS) | The app declares add-only Photos access. You can save a selected capture to Photos from the system share sheet. |

Permission declarations are in the [iOS Info.plist](ios/Config/ImHere-Info.plist), [iOS build settings](ios/Config/Shared.xcconfig), and [Android manifest](android/app/src/main/AndroidManifest.xml).

## Sharing and backups

When you share a capture, the system share sheet gives the selected destination access to that copy. On iOS, you can manually export a `.iminbackup` file containing your attendance records, settings, photos, and videos. Choose where to store it in Files, including a cloud provider if you use one. The file is unencrypted, and you manage access to it. Restoring a backup replaces the app's current data with the contents of that file. Android does not yet support exporting or restoring backups.
