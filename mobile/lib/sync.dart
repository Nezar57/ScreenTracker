import 'dart:convert';

import 'package:http/http.dart' as http;

const endpoint = 'https://nextsteppt.online/screentracker/index.php';
const appVersion = '1.1.0';

String dateKey(DateTime d) => d.toIso8601String().split('T').first;

String duration(int seconds) {
  if (seconds < 60) return '${seconds}s';
  String pad(int i) => i.toString().padLeft(2, '0');
  return '${seconds ~/ 3600}h ${pad(seconds ~/ 60 % 60)}m ${pad(seconds % 60)}s';
}

String limitText(int minutes) {
  if (minutes == 0) return 'Off';
  if (minutes < 60) return '$minutes min';
  if (minutes % 60 == 0) return '${minutes ~/ 60} h';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String formatDateRange(String endDay, int span) {
  final end = DateTime.parse(endDay);
  if (span <= 1) {
    final wd = _weekdays[end.weekday - 1];
    final mon = _months[end.month - 1];
    return '$wd, ${end.day} $mon ${end.year}';
  }
  final start = DateTime(end.year, end.month, end.day - (span - 1));
  final sMon = _months[start.month - 1];
  final eMon = _months[end.month - 1];
  return '${start.day} $sMon – ${end.day} $eMon ${end.year}';
}

String formatClockTime(DateTime time) {
  String pad(int i) => i.toString().padLeft(2, '0');
  return '${time.year}-${pad(time.month)}-${pad(time.day)} '
      '${pad(time.hour)}:${pad(time.minute)}:${pad(time.second)}';
}

String label(String key) =>
    const {
      'msedge': 'Microsoft Edge',
      'chatgpt': 'ChatGPT',
      'chrome': 'Google Chrome',
      'firefox': 'Firefox',
      'code': 'Visual Studio Code',
      'screentracker': 'ScreenTracker',
    }[key.toLowerCase()] ??
    key;

const hidden = {
  'explorer',
  'applicationframehost',
  'lockapp',
  'logonui',
  'searchhost',
  'startmenuexperiencehost',
  'shellexperiencehost',
  'screenclippinghost',
  'idle',
  'textinputhost',
  'sihost',
  'widgets',
  'widgetservice',
  'dwm',
  'runtimebroker',
};

String validateServer(String value) {
  final trimmed = value.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasFragment ||
      uri.scheme != 'https') {
    throw 'Enter a valid HTTPS server address.';
  }
  return uri.toString();
}

typedef Json = Map<String, dynamic>;

class Expired implements Exception {}

class Api {
  final String url;
  final String token;
  const Api([this.url = endpoint, this.token = '']);

  Future<Json> call(String action, [Json fields = const {}]) async {
    final normalized = validateServer(url);
    final uri = Uri.parse(normalized);
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'action': action, 'token': token, ...fields});
    final response = await request
        .send()
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 18));
    if (response.statusCode == 401 && token.isNotEmpty) throw Expired();
    final result = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
    if (result['error'] is String) throw result['error'] as String;
    if (response.statusCode != 200) {
      throw 'Server unavailable. Please try again.';
    }
    return result;
  }

  /// Checks whether the configured endpoint is reachable and speaking JSON.
  /// Returns a short human-readable status or throws a message on failure.
  Future<String> ping() async {
    final normalized = validateServer(url);
    final uri = Uri.parse(normalized);
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = '{}';
    final response = await request
        .send()
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    if (response.statusCode == 401 || response.statusCode == 400 || response.statusCode == 200) {
      try {
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (body is Map) return 'Connected · ScreenTracker server is online.';
      } catch (_) {}
    }
    throw 'Unexpected response (HTTP ${response.statusCode}) from server.';
  }

  Future<Api> signIn(
    String email,
    String password, {
    bool register = false,
  }) async {
    final json = await call(register ? 'register' : 'login', {
      'email': email.trim().toLowerCase(),
      'password': password,
    });
    return Api(validateServer(url), json['token'] as String);
  }

  Future<Report> stats(String day, int span) async =>
      Report(await call('stats', {'day': day, 'span': span}));
}

class Report {
  final Json data;
  final Map<String, int> apps = {};
  late final int elapsed;
  late final DateTime? last;
  int get combined => apps.values.fold(0, (a, b) => a + b);

  Report(this.data) {
    final list = data['apps'];
    if (list is List) {
      for (final row in list) {
        final key = row['app'] as String;
        if (hidden.contains(key.toLowerCase())) continue;
        final seconds = (row['seconds'] as num).toInt();
        if (seconds > 0) apps[key] = seconds;
      }
    }
    elapsed = (data['elapsed'] as num?)?.toInt() ?? 0;
    final rawLast = data['last'];
    if (rawLast is String && rawLast.isNotEmpty) {
      final normalized = rawLast.contains('T')
          ? rawLast
          : rawLast.replaceFirst(' ', 'T');
      last = DateTime.tryParse(
        normalized.endsWith('Z') ? normalized : '${normalized}Z',
      )?.toLocal();
    } else {
      last = null;
    }
  }
}

String? reminder(String key, int seconds, Map<String, int> limits) {
  final minutes = limits[key] ?? limits[''] ?? 120;
  if (minutes <= 0 || seconds < minutes * 60) return null;
  final time = [
    if (minutes >= 60) '${minutes ~/ 60}h',
    if (minutes % 60 > 0) '${minutes % 60}m',
  ].join(' ');
  return limits.containsKey(key)
      ? "You've reached your $time daily limit for ${label(key)}."
      : "You've used ${label(key)} for $time today. Maybe you should take a break now.";
}

String? dueAlertMessage(
  Map<String, int> apps,
  Map<String, int> limits,
) {
  final custom = <String>[];
  final defaults = <String>[];
  for (final entry in apps.entries) {
    final key = entry.key;
    final mins = limits[key] ?? limits[''] ?? 120;
    if (mins <= 0 || entry.value < mins * 60) continue;
    final summary = '${label(key)} (${limitText(mins)})';
    if (limits.containsKey(key)) {
      custom.add(summary);
    } else {
      defaults.add(summary);
    }
  }
  if (custom.isEmpty && defaults.isEmpty) return null;
  final parts = <String>[];
  if (custom.isNotEmpty) {
    parts.add("You've reached your daily limit for ${custom.join(', ')}.");
  }
  if (defaults.isNotEmpty) {
    parts.add(
      "You've used ${defaults.join(', ')} today. Maybe you should take a break now.",
    );
  }
  return parts.join(' ');
}
