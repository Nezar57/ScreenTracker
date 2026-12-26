# ScreenTracker for Android

The Flutter app displays Windows usage by app and date, caches the latest report and supports optional break reminders. Use the same HTTPS server and account on both devices.

Run these commands from this directory with Flutter and the Android SDK installed.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The default build uses a development signing key. Configure your own signing key before distributing a production build. See the [project guide](../README.md) for hosting and Windows setup.
