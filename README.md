# ScreenTracker

Windows tracks open application process names and elapsed seconds locally. Android reads the signed-in account's uploaded totals. Neither side needs Firebase for reporting.

## Hosted account service

The Windows default is https://nextsteppt.online/screentracker/index.php. The server stores account data and synchronized usage. Choose Profile → Create account. Check the local history option only if these records belong to that account. The local profile is separate after import.

The live cPanel deployment uses the output of `C:\xampp\php\php.exe backend/build-hosted.php` in dist/hosted. Only index.php goes in public_html/screentracker. The private file st-private-db.php in the account home returns a PHP array containing DSN, user and password. Keep it outside public_html. This deployment uses the existing tables and SELECT, INSERT, UPDATE and DELETE permissions. The initial schema creation required temporary CREATE and REFERENCES permissions. The hosted build limits registration and sign-in attempts per IP per 15-minute interval. Check hosting and domain renewals before expiry.

## Windows

Open ScreenTracker from Start or double-click the tray icon. Closing hides the window. Right-click the icon to exit. Switch light and dark modes in the sidebar. The segmented bar shows each app’s share of combined application time. The installed copy lives under %LOCALAPPDATA%\ScreenTracker\App. Windows sign-in startup can be changed in Settings.

Tracking starts in a local profile. In Settings, save the complete HTTPS URL ending in /index.php. Choose Sign in from the dashboard, or Create account in Profile. Enter your email and a 10–72 byte password. Check **Move my local history into this account** before creating the account or signing in to move existing local history into it. Leave it unchecked to keep the history separate. Only import history that belongs to you.

The desktop shows the current profile on this PC. Account data is partitioned by server URL, user ID and email. Use the same URL each time. Disconnecting switches to local recording. Pending account records resume uploading when you sign back into that same account. If a session expires, disconnect and sign in again. The phone combines all PCs on the account, so concurrent PC sessions add together. Dates use each PC's calendar. The phone selects today using its own date.

Each second, all non-minimized application windows count, even if covered. Multiple windows of one process name count once. Total screen time advances once per second with any qualifying app. Idle, locked and display-off time can count while Windows is awake. Only File Explorer folder windows count for Explorer. Application Frame Host is excluded. Hidden tray helpers, desktop wallpaper and taskbar are excluded. Browser tabs share a browser process name. During sync, a leading colon on concurrent app rows excludes those seconds from the elapsed total. Use the updated backend and Android app together.

SQLite files under %LOCALAPPDATA%\ScreenTracker are local, unencrypted usage history. Session tokens use Windows DPAPI. The app freezes pending rows before sending batches of up to 250. A server transaction must succeed before local acknowledgment. The server's unique account/record key prevents retries adding seconds twice. Sync attempts run roughly every 30 seconds. The phone refreshes every 30 seconds while active or on pull-down. Last upload means last new record, not current PC connectivity.

## Windows break reminders

Open Break reminders in the sidebar. Search the dropdown by name or executable. It combines Windows application shortcuts, installed desktop programs, and previously recorded apps. Entries marked Choose .exe need a manual link. For portable apps or games with a separate launcher, browse for the executable that owns the actual window. Selecting a file does not run it. Select the default or an app, set hours and minutes, and click Save reminder. To mute it, clear Notify me after and save. Use default removes an override. The initial default is two hours. Each profile has its own local settings. Open, non-minimized time accumulates across sessions until local midnight. If an open app already meets the limit, the next sample can trigger the reminder. A reminder fires at most once per app per day, even after a restart. It never blocks the app. Windows can suppress tray notifications. A dashboard message also appears. Custom limits show a limit-reached message. Default reminders suggest taking a break.

## Local development

From PowerShell in this directory run `./Start-Local.ps1` after a restart. Requires XAMPP under C:\xampp. It uses PHP on 127.0.0.1 port 8787 and a separate MariaDB data directory under %LOCALAPPDATA%\ScreenTracker\development on port 33871. It does not need Apache or the default XAMPP database. Use http://127.0.0.1:8787/index.php on the PC. The local root password is in development\db.key. Keep it private. Never expose this development server to the internet.

To stop a background instance run `Remove-Item -LiteralPath "$env:LOCALAPPDATA\ScreenTracker\development\running"`. For an interactive instance press Enter in its console. Local accounts are for testing. A hosted server is a separate account space. If you intend to use a remote host, keep recording locally until you have its URL. To migrate a development account, finish syncing, then transfer the entire database to the new empty host, preserving user IDs. Existing uploaded history remains visible on Android. Windows starts a separate local cache for the new URL.

## Hosting

1. Create an empty MySQL 8 database with utf8mb4. Import [schema.sql](backend/schema.sql) as an administrator. Create an application user with SELECT, INSERT, UPDATE and DELETE only on this database.
2. Serve only [index.php](backend/index.php) and [notify.php](backend/notify.php) from a PHP 8.2+ HTTPS endpoint. Use PDO MySQL, mbstring, curl and OpenSSL. Keep the project, schema, keys and database files outside the public web root. Restrict direct web access to index.php. Do not log request bodies. Configure registration and login rate limits before public use.
3. Supply ST_DSN (for example mysql:host=127.0.0.1;dbname=screentracker;charset=utf8mb4), ST_USER and ST_PASS through the PHP process environment. Use a private database connection on the same server. Back up the database regularly.
4. Use the same full HTTPS endpoint on Windows and Android. Create the account once. Use Sign in on the second device. Install dist/ScreenTracker.apk on Android for testing. It is signed with a development key. Use your own signing key for distribution.

## Optional Firebase notifications

Register the Android package dev.screentracker.screentracker in Firebase. Enable FCM HTTP v1. Store a dedicated FCM service account JSON outside the web root, readable only by the backend. Set ST_FIREBASE to the absolute path on the server. Never package that JSON in Flutter.

From mobile, rebuild with the Android client values from Firebase.

```
flutter build apk --release --dart-define=FCM_PROJECT=PROJECT_ID --dart-define=FCM_APP=ANDROID_APP_ID --dart-define=FCM_SENDER=PROJECT_NUMBER --dart-define=FCM_KEY=ANDROID_API_KEY
```

Grant notification permission on Android. On sync, the server checks the PC's current date against users.goal in seconds (default 21600). One daily threshold alert is attempted for registered phones. Foreground presentation, notification preferences and scheduled summaries are not included. The supplied APK has notifications disabled until rebuilt with your Firebase settings.

## Build and test

Requires .NET 11 Desktop Runtime, .NET 11 SDK for building, Flutter and Android SDK. Exit the tray app before reinstalling.

```powershell
dotnet publish desktop -c Release -o dist/windows
./Install-Windows.ps1
./Start-Local.ps1 -Test
Set-Location mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The integration test starts a fresh temporary MariaDB and PHP server on loopback ports 33872 and 8788. It checks local import, SQLite persistence, immutable retries, separate sign-ins, duplicate prevention, totals, account isolation and logout. It does not simulate physical lock, sleep or an actual Android device.
