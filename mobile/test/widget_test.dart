import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:screentracker/main.dart';
import 'package:screentracker/sync.dart';

void main() {
  test('Windows totals preserve seconds and overlapping applications', () {
    final data = Report({
      'apps': [
        {'app': 'msedge', 'seconds': 3661},
        {'app': 'ChatGPT', 'seconds': 2400},
        {'app': 'explorer', 'seconds': 5},
        {'app': 'ApplicationFrameHost', 'seconds': 2},
      ],
      'elapsed': 3702,
      'last': '2026-12-23 03:15:00',
    });
    expect(data.combined, 6061);
    expect(data.elapsed, 3702);
    expect(duration(data.elapsed), '1h 01m 42s');
    expect(duration(8), '8s');
    expect(label('msedge'), 'Microsoft Edge');
    expect(data.last!.toUtc().hour, 3);
    expect(data.apps.length, 2);
  });

  test('limitText, date formatting, and server validation match desktop', () {
    expect(limitText(0), 'Off');
    expect(limitText(45), '45 min');
    expect(limitText(120), '2 h');
    expect(limitText(90), '1 h 30 min');
    expect(formatDateRange('2026-12-23', 1), 'Wed, 23 Dec 2026');
    expect(formatDateRange('2026-12-23', 7), '17 Dec – 23 Dec 2026');
    expect(validateServer(endpoint), endpoint);
    expect(() => validateServer('http://example.com/index.php'), throwsA(isA<String>()));
  });

  test('daily break default, custom override, and combined alert message', () {
    expect(reminder('game', 7199, {}), isNull);
    expect(reminder('game', 7200, {}), contains('take a break'));
    expect(reminder('game', 3600, {'game': 60}), contains('daily limit'));
    expect(reminder('game', 7200, {'game': 0}), isNull);
    final alert = dueAlertMessage(
      {'msedge': 7200, 'code': 3600},
      {'code': 60},
    );
    expect(alert, contains('Visual Studio Code (1 h)'));
    expect(alert, contains('Microsoft Edge (2 h)'));
  });

  testWidgets('all desktop pages are reachable and server is preconfigured', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const Tracker());
    await tester.pumpAndSettle();

    // Persistent sidebar + Dashboard hero visible on wide layout
    expect(find.text('SYNCED PCS   /   SCREEN TIME'), findsOneWidget);
    expect(find.text('App time breakdown'), findsOneWidget);
    expect(find.text('Applications'), findsOneWidget);
    expect(find.text('ScreenTracker'), findsOneWidget);

    // Navigate to Break reminders
    await tester.tap(find.text('Break reminders').first);
    await tester.pumpAndSettle();
    expect(find.text('Daily limits'), findsOneWidget);
    expect(find.text('Notify me after'), findsOneWidget);
    expect(find.text('Save reminder'), findsOneWidget);

    // Navigate to Settings and verify hosted server address is preconfigured
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Account server'), findsOneWidget);
    expect(find.text(endpoint), findsWidgets);
    expect(find.text('Check connection'), findsOneWidget);

    // Navigate to About
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('How time is counted'), findsOneWidget);
    expect(find.text('Data and privacy'), findsOneWidget);

    // Navigate to Profile -> Sign in -> Create account
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Local profile'), findsWidgets);
    expect(find.text('This device'), findsOneWidget);
    await tester.tap(find.text('Sign in').last);
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
    await tester.tap(find.text('New to ScreenTracker? Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Create your ScreenTracker account'), findsOneWidget);
  });

  testWidgets('narrow phone layout opens navigation drawer', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const Tracker());
    await tester.pumpAndSettle();

    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();

    expect(find.text('Break reminders'), findsWidgets);
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('About'), findsOneWidget);
    await tester.tap(find.text('About'));
    await tester.pumpAndSettle();
    expect(find.text('How time is counted'), findsOneWidget);
  });
}
