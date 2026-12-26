import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:workmanager/workmanager.dart';

import 'sync.dart';

const storage = FlutterSecureStorage();
final alerts = FlutterLocalNotificationsPlugin();
const job = 'screen-breaks';
String scope(String host, String email) =>
    base64Url.encode(utf8.encode('$host|${email.toLowerCase().trim()}'));
Future<Map<String, int>> readRules(String key) async => Map<String, int>.from(
  jsonDecode(await storage.read(key: 'rules$key') ?? '{}'),
);
Future<void> initAlerts() async {
  await alerts.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('ic_tracker'),
    ),
  );
}

Future<bool> enableAlerts() async {
  await initAlerts();
  final android = alerts
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  if (await android?.requestNotificationsPermission() != true) return false;
  await Workmanager().registerPeriodicTask(
    job,
    job,
    frequency: const Duration(minutes: 15),
    constraints: Constraints(networkType: NetworkType.connected),
  );
  return true;
}

Future<void> checkAlerts(Api api, String key, Report report, String day) async {
  if (day != dateKey(DateTime.now()) ||
      await storage.read(key: 'enabled$key') != 'yes') {
    return;
  }
  final rules = await readRules(key);
  final state = jsonDecode(await storage.read(key: 'sent$key') ?? '{}');
  final sent = state['date'] == day && state['apps'] is Map
      ? Map<String, String>.from(state['apps'])
      : <String, String>{};
  for (final entry in report.apps.entries) {
    final name = entry.key;
    final text = reminder(name, entry.value, rules);
    if (text == null || sent[name] == text) continue;
    final delta = entry.value - (rules[name] ?? rules[''] ?? 120) * 60;
    final session = jsonDecode(await storage.read(key: 'session') ?? 'null');
    if (session == null || session[2] != api.token) return;
    await initAlerts();
    await alerts.show(
      id: name.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) & 0x7fffffff),
      title: delta < 0
          ? '10-minute warning'
          : delta >= 900
          ? 'Break reminder'
          : rules.containsKey(name)
          ? 'Daily app limit reached'
          : 'Time for a break',
      body: text,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'pc_breaks',
          'PC break reminders',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
    sent[name] = text;
    await storage.write(
      key: 'sent$key',
      value: jsonEncode({'date': day, 'apps': sent}),
    );
  }
}

@pragma('vm:entry-point')
void background() {
  Workmanager().executeTask((task, input) async {
    try {
      final session = jsonDecode(await storage.read(key: 'session') ?? 'null');
      if (session == null) return true;
      final key = scope(session[0], session[1]);
      if (await storage.read(key: 'enabled$key') != 'yes') return true;
      final api = Api(session[0], session[2]);
      final day = dateKey(DateTime.now());
      await checkAlerts(api, key, await api.stats(day, 1), day);
      return true;
    } on Expired {
      return true;
    } catch (_) {
      return false;
    }
  });
}
