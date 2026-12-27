import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:workmanager/workmanager.dart';

import 'reminders.dart';
import 'sync.dart';
import 'theme.dart';
import 'widgets.dart';

const project = String.fromEnvironment('FCM_PROJECT');

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Workmanager().initialize(background);
  } catch (_) {}
  if (project.isNotEmpty) {
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: String.fromEnvironment('FCM_KEY'),
          appId: String.fromEnvironment('FCM_APP'),
          messagingSenderId: String.fromEnvironment('FCM_SENDER'),
          projectId: project,
        ),
      );
    } catch (_) {}
  }
  runApp(const Tracker());
}

class Tracker extends StatefulWidget {
  const Tracker({super.key});
  @override
  State<Tracker> createState() => _TrackerState();
}

class _TrackerState extends State<Tracker> {
  ThemeMode mode = ThemeMode.system;

  @override
  void initState() {
    super.initState();
    restoreTheme();
  }

  Future<void> restoreTheme() async {
    try {
      final key = await storage.read(key: 'theme');
      if (mounted) {
        setState(
          () => mode = ThemeMode.values.firstWhere(
            (m) => m.name == key,
            orElse: () => ThemeMode.system,
          ),
        );
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ScreenTracker',
    debugShowCheckedModeBanner: false,
    theme: buildTrackerTheme(Brightness.light),
    darkTheme: buildTrackerTheme(Brightness.dark),
    themeMode: mode,
    home: Dashboard(
      mode: mode,
      onTheme: (m) {
        setState(() => mode = m);
        storage.write(key: 'theme', value: m.name);
      },
    ),
  );
}

class Dashboard extends StatefulWidget {
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onTheme;
  const Dashboard({super.key, required this.mode, required this.onTheme});

  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  final scaffoldKey = GlobalKey<ScaffoldState>();
  final scroll = ScrollController();

  final email = TextEditingController();
  final password = TextEditingController();
  final hours = TextEditingController(text: '2');
  final minutes = TextEditingController(text: '00');

  Api api = const Api();
  String signedEmail = '';
  String profile = '';

  AppPage page = AppPage.dashboard;
  int span = 1;
  bool customRange = false;
  String? fixed;

  bool busy = true;
  bool obscure = true;
  bool offline = false;
  bool notify = false;
  bool enabled = true;
  bool autoRefresh = true;
  bool foreground = true;

  String status = 'Waiting to connect';
  String authError = '';
  String accountMessage = '';
  String reminderResult = '';
  String alertMessage = '';
  String dismissedAlert = '';

  bool editingLimit = false;
  void editLimit(String key) {
    setState(() {
      selectApp(key);
      editingLimit = true;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  String selectedApp = '';
  String loaded = '';
  Report? report;
  DateTime? lastRefreshed;

  final known = <String>{};
  Map<String, int> rules = {};
  Timer? timer;
  StreamSubscription<String>? push;

  String get day => fixed ?? dateKey(DateTime.now());
  String get period => '$day-$span';
  bool get signed => api.token.isNotEmpty;
  String get currentProfileKey =>
      signed ? profile : scope(endpoint, '__local__');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    restore();
    timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (foreground &&
          autoRefresh &&
          signed &&
          !busy &&
          ModalRoute.of(context)?.isCurrent == true) {
        load();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    if (foreground &&
        autoRefresh &&
        signed &&
        !busy &&
        ModalRoute.of(context)?.isCurrent == true) {
      load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    push?.cancel();
    scroll.dispose();
    for (final c in [email, password, hours, minutes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> restore() async {
    try {
      final savedAuto = await storage.read(key: 'auto_refresh');
      if (savedAuto != null) autoRefresh = savedAuto != 'no';

      final rawSession = await storage.read(key: 'session');
      final session = jsonDecode(rawSession ?? 'null');
      if (session is List && session.length >= 3) {
        final serverUrl = session[0] as String;
        signedEmail = session[1] as String;
        email.text = signedEmail;
        api = Api(serverUrl, session[2] as String);
        await setupProfile(registerPush: true);
      } else {
        await setupProfile(registerPush: false);
        status = 'Local profile · Sign in to sync';
      }
    } catch (_) {
      status = 'Could not restore your session. Sign in again.';
    }
    if (!mounted) return;
    setState(() => busy = false);
    if (signed) {
      load();
    }
  }

  Future<void> setupProfile({required bool registerPush}) async {
    profile = signed
        ? scope(api.url, signedEmail)
        : scope(endpoint, '__local__');
    rules = await readRules(profile);
    notify = await storage.read(key: 'enabled$profile') == 'yes';
    known
      ..clear()
      ..addAll(rules.keys.where((k) => k.isNotEmpty));
    final savedKnown = jsonDecode(
      await storage.read(key: 'known$profile') ?? '[]',
    );
    if (savedKnown is List) {
      known.addAll(savedKnown.whereType<String>());
    }
    selectApp('');
    if (registerPush && project.isNotEmpty && Firebase.apps.isNotEmpty) {
      await push?.cancel();
      push = FirebaseMessaging.instance.onRegistered.listen((id) async {
        try {
          if (signed) await api.call('push', {'id': id});
        } catch (_) {}
      });
      unawaited(FirebaseMessaging.instance.register().catchError((_) {}));
    }
  }

  Future<void> clearSession() async {
    await storage.delete(key: 'session');
    api = const Api();
    signedEmail = '';
    email.clear();
    password.clear();
    span = 1;
    fixed = null;
    customRange = false;
    report = null;
    loaded = '';
    offline = false;
    lastRefreshed = null;
    alertMessage = '';
    dismissedAlert = '';
    status = 'Local profile · Sign in to sync';
    await push?.cancel();
    try {
      await Workmanager().cancelByUniqueName(job);
      await alerts.cancelAll();
    } catch (_) {}
    await setupProfile(registerPush: false);
  }

  void showPage(AppPage next, {bool closeDrawer = true}) {
    if (closeDrawer && scaffoldKey.currentState?.isDrawerOpen == true) {
      Navigator.of(context).pop();
    }
    setState(() {
      page = next;
      if (next.isAuth) {
        password.clear();
        authError = '';
      }
      if (next == AppPage.reminders) {
        editingLimit = false;
        reminderResult = '';
      }
      if (next == AppPage.profile) {
        accountMessage = '';
      }
    });
    if (scroll.hasClients) {
      scroll.jumpTo(0);
    }
  }

  Future<void> load([String action = 'stats']) async {
    if (busy) return;
    setState(() {
      busy = true;
      if (action == 'login' || action == 'register') authError = '';
      if (action == 'logout') accountMessage = '';
      if (action == 'stats') status = 'Syncing…';
    });

    try {
      if (action == 'logout') {
        try {
          await api.call('logout');
        } on Expired {
          // Already revoked on the server.
        } catch (_) {
          accountMessage =
              'Disconnected locally. Server session could not be revoked.';
        }
        await clearSession();
        page = AppPage.profile;
        return;
      }

      if (action == 'login' || action == 'register') {
        FocusManager.instance.primaryFocus?.unfocus();
        const address = endpoint;
        final mail = email.text.trim().toLowerCase();
        if (mail.isEmpty || !mail.contains('@') || password.text.isEmpty) {
          throw 'Enter your email and password.';
        }
        final next = await Api(address)
            .signIn(mail, password.text, register: action == 'register');
        if (!mounted) return;
        try {
          await storage.write(
            key: 'session',
            value: jsonEncode([address, mail, next.token]),
          );
        } catch (_) {
          throw 'Sign-in succeeded but Android could not securely save the session. Check device storage and retry.';
        }
        password.clear();
        signedEmail = mail;
        email.text = mail;
        api = next;
        try {
          await setupProfile(registerPush: true);
        } catch (_) {
          rules.clear();
          known.clear();
          notify = false;
          reminderResult =
              'Could not load saved reminders. Reopen the app to retry.';
        }
        span = 1;
        fixed = null;
        customRange = false;
        report = null;
        loaded = '';
        alertMessage = '';
        dismissedAlert = '';
        page = AppPage.dashboard;
      }

      if (!signed) return;

      final requested = period;
      final end = day;
      if (requested != loaded) {
        report = null;
        offline = false;
      }
      final cache = 'latest$profile';

      try {
        final fresh = await api.stats(end, span);
        report = fresh;
        loaded = requested;
        offline = false;
        lastRefreshed = DateTime.now();
        status = 'Up to date';

        final count = known.length;
        known.addAll(fresh.apps.keys);
        try {
          await storage.write(
            key: cache,
            value: jsonEncode([requested, fresh.data]),
          );
          if (count != known.length) {
            await storage.write(
              key: 'known$profile',
              value: jsonEncode(known.toList()),
            );
          }
        } catch (_) {
          status = 'Loaded · could not cache offline';
        }

        // Evaluate in-app alert banner + optional Android notification on today's totals.
        final today = dateKey(DateTime.now());
        if (span == 1 && end == today) {
          _updateAlertBanner(fresh.apps);
          if (notify) {
            try {
              await checkAlerts(api, profile, fresh, today);
            } catch (_) {}
          }
        } else if (notify) {
          try {
            final current = await api.stats(today, 1);
            _updateAlertBanner(current.apps);
            await checkAlerts(api, profile, current, today);
          } catch (_) {}
        }
      } on Expired {
        rethrow;
      } catch (e) {
        offline = true;
        if (report == null) {
          final cached = jsonDecode(await storage.read(key: cache) ?? 'null');
          if (cached is List && cached.length >= 2 && cached[0] == requested) {
            report = Report(Map<String, dynamic>.from(cached[1] as Map));
            loaded = requested;
          }
        }
        status = report != null
            ? 'Offline · showing last synced report'
            : e is String
            ? e
            : 'Offline or sync failed · retrying';
      }
    } on Expired {
      await clearSession();
      accountMessage = 'Session expired. Sign in again.';
      status = 'Session expired · Sign in again';
      page = AppPage.profile;
    } catch (e) {
      final msg = e is String
          ? e
          : 'Could not connect to ScreenTracker. Check your internet connection and try again.';
      if (action == 'login' || action == 'register') {
        authError = msg;
      } else {
        status = msg;
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _updateAlertBanner(Map<String, int> apps) {
    if (!notify) {
      alertMessage = '';
      return;
    }
    final msg = dueAlertMessage(apps, rules) ?? '';
    if (msg.isEmpty) {
      alertMessage = '';
    } else if (msg != dismissedAlert) {
      alertMessage = msg;
    }
  }

  Future<void> toggleAutoRefresh(bool value) async {
    setState(() => autoRefresh = value);
    try {
      await storage.write(key: 'auto_refresh', value: value ? 'yes' : 'no');
    } catch (_) {}
  }

  void selectApp(String key) {
    selectedApp = key;
    final limit = rules[key] ?? rules[''] ?? 120;
    enabled = limit > 0;
    final value = enabled ? limit : 120;
    hours.text = '${value ~/ 60}';
    minutes.text = (value % 60).toString().padLeft(2, '0');
    reminderResult = '';
  }

  Future<void> saveLimit({bool reset = false}) async {
    final h = int.tryParse(hours.text) ?? -1;
    final m = int.tryParse(minutes.text) ?? -1;
    if (!reset &&
        enabled &&
        (h < 0 ||
            h > 24 ||
            m < 0 ||
            m > 59 ||
            h * 60 + m < 1 ||
            h * 60 + m > 1440)) {
      setState(
        () => reminderResult =
            'Enter a time from 1 minute to 24 hours. Minutes must be 0–59.',
      );
      return;
    }
    if (busy) return;
    setState(() => busy = true);
    final next = {...rules};
    if (reset) {
      next.remove(selectedApp);
    } else {
      next[selectedApp] = enabled ? h * 60 + m : 0;
    }
    try {
      await storage.write(
        key: 'rules$currentProfileKey',
        value: jsonEncode(next),
      );
      if (selectedApp.isNotEmpty) {
        known.add(selectedApp);
        await storage.write(
          key: 'known$currentProfileKey',
          value: jsonEncode(known.toList()),
        );
      }
      if (!mounted) return;
      setState(() {
        rules = next;
        selectApp(selectedApp);
        editingLimit = false;
        reminderResult = reset
            ? 'App limit deleted. The default now applies.'
            : 'Limit saved on this phone.';
        if (report != null && span == 1 && day == dateKey(DateTime.now())) {
          _updateAlertBanner(report!.apps);
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => reminderResult = 'Could not save. Check local storage.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> toggleNotifications(bool value) async {
    setState(() => busy = true);
    try {
      if (value && !await enableAlerts()) {
        throw 'Allow notifications in Android settings to receive reminders.';
      }
      if (!value) {
        try {
          await Workmanager().cancelByUniqueName(job);
        } catch (_) {}
      }
      await storage.write(
        key: 'enabled$currentProfileKey',
        value: value ? 'yes' : 'no',
      );
      notify = value;
      if (!value) alertMessage = '';
      reminderResult = '';
    } catch (e) {
      reminderResult = e is String ? e : 'Could not update notifications.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (notify && signed && mounted) load();
  }

  Widget enter(Object id, Widget child) {
    return TweenAnimationBuilder<double>(
      key: ValueKey(id),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 190),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0.0, end: 1.0),
      builder: (_, v, body) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: body),
      ),
      child: child,
    );
  }

  Future<void> customDates() async {
    var start = DateTime.parse(day);
    DateTime? finish;
    if (customRange && span > 1) {
      finish = start;
      start = DateTime(start.year, start.month, start.day - span + 1);
    }
    final today = DateUtils.dateOnly(DateTime.now());
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (c, update) {
          Future<void> select(bool first) async {
            final d = await showDatePicker(
              context: c,
              firstDate: first ? DateTime(2000) : start,
              lastDate: today,
              initialDate: first ? start : finish ?? start,
              helpText: first ? 'Start date' : 'End date',
            );
            if (!c.mounted || d == null) return;
            update(() {
              if (first) {
                start = d;
                if (finish?.isBefore(d) ?? false) finish = null;
              } else {
                finish = d;
              }
            });
          }

          return AlertDialog(
            backgroundColor: c.palette.surface,
            title: const Text('Custom dates'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('Choose a day or add an end date for a range.'),
                  const SizedBox(height: 16),
                  const Text('Start date'),
                  TintedBtn(
                    text: formatDateRange(dateKey(start), 1),
                    onPressed: () => select(true),
                  ),
                  const SizedBox(height: 12),
                  const Text('End date (optional)'),
                  TintedBtn(
                    text: finish == null
                        ? 'Add end date'
                        : formatDateRange(dateKey(finish!), 1),
                    onPressed: () => select(false),
                  ),
                  if (finish != null)
                    TextButton(
                      onPressed: () => update(() => finish = null),
                      child: const Text('Clear end date'),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel'),
              ),
              PrimaryBtn(
                label: 'Apply',
                onPressed: () => Navigator.pop(dialog, true),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || ok != true) return;
    final end = finish ?? start;
    final days =
        DateTime.utc(
          end.year,
          end.month,
          end.day,
        ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
        1;
    changeRange(days, dateKey(end), custom: true);
  }

  void changeRange(int days, String? end, {bool custom = false}) {
    if (busy) return;
    customRange = custom;
    setState(() {
      span = days;
      fixed = end;
      if (signed) report = null;
    });
    if (signed) load();
  }

  void shiftDay(int delta) {
    final d = DateTime.parse(day);
    final next = dateKey(DateTime(d.year, d.month, d.day + delta));
    changeRange(
      span,
      next.compareTo(dateKey(DateTime.now())) >= 0 && !customRange
          ? null
          : next,
      custom: customRange,
    );
  }

  Future<void> pickDay() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(day),
      firstDate: DateTime(2000),
      lastDate: DateTime.now(),
    );
    if (mounted && d != null && !busy) {
      changeRange(
        span,
        dateKey(d) == dateKey(DateTime.now()) ? null : dateKey(d),
      );
    }
  }

  Future<void> addCustomApp() async {
    final ctrl = TextEditingController();
    final err = ValueNotifier<String>('');
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: context.palette.surface,
        title: const Text('Add application'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Enter the Windows process name (without .exe), for example chrome, code, or blender.',
              style: TextStyle(fontSize: 14, color: context.palette.muted),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'App or executable name',
              ),
              onSubmitted: (_) {
                final cleaned = ctrl.text.trim().replaceAll(
                  RegExp(r'\.exe$', caseSensitive: false),
                  '',
                );
                if (cleaned.isEmpty) {
                  err.value = 'Enter an application name.';
                } else if (hidden.contains(cleaned.toLowerCase())) {
                  err.value = 'This Windows process is excluded from tracking.';
                } else {
                  Navigator.pop(c, cleaned);
                }
              },
            ),
            ValueListenableBuilder<String>(
              valueListenable: err,
              builder: (_, v, _) => v.isEmpty
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        v,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.palette.warning,
                        ),
                      ),
                    ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          PrimaryBtn(
            label: 'Add',
            onPressed: () {
              final cleaned = ctrl.text.trim().replaceAll(
                RegExp(r'\.exe$', caseSensitive: false),
                '',
              );
              if (cleaned.isEmpty) {
                err.value = 'Enter an application name.';
              } else if (hidden.contains(cleaned.toLowerCase())) {
                err.value = 'This Windows process is excluded from tracking.';
              } else {
                Navigator.pop(c, cleaned);
              }
            },
          ),
        ],
      ),
    );
    ctrl.dispose();
    err.dispose();
    if (result != null && mounted) {
      known.add(result);
      await storage.write(
        key: 'known$currentProfileKey',
        value: jsonEncode(known.toList()),
      );
      if (mounted) editLimit(result);
    }
  }

  Future<void> chooseApp() async {
    var filter = '';
    final list = [
      ...known.toList()..sort(
        (a, b) => label(a).toLowerCase().compareTo(label(b).toLowerCase()),
      ),
    ];
    final p = context.palette;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final matches = list.where((k) {
            if (filter.isEmpty) return true;
            if (k.isEmpty) {
              return 'default for all apps'.contains(filter);
            }
            return label(k).toLowerCase().contains(filter) ||
                k.toLowerCase().contains(filter);
          }).toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              18,
              18,
              16 + MediaQuery.viewInsetsOf(c).bottom,
            ),
            child: SizedBox(
              height: MediaQuery.sizeOf(c).height * 0.65,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    autofocus: false,
                    decoration: InputDecoration(
                      prefixIcon: Icon(Icons.search, color: p.muted),
                      hintText: 'Search by app or executable name',
                    ),
                    onChanged: (v) =>
                        update(() => filter = v.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: matches.isEmpty
                        ? Center(
                            child: Text(
                              'No matches. Use "Add app" to enter an executable name.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.muted, fontSize: 15),
                            ),
                          )
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (_, i) {
                              final k = matches[i];
                              final active = selectedApp == k;
                              final custom =
                                  k.isNotEmpty && rules.containsKey(k);
                              final limit = rules[k] ?? rules[''] ?? 120;
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Material(
                                  color: active ? p.tint : Colors.transparent,
                                  borderRadius: BorderRadius.circular(8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => Navigator.pop(c, k),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 11,
                                      ),
                                      child: Row(
                                        children: [
                                          if (k.isNotEmpty) ...[
                                            AppBadge(
                                              appKey: k,
                                              color: baseAppColor(k),
                                              size: 26,
                                            ),
                                            const SizedBox(width: 10),
                                          ] else ...[
                                            Icon(
                                              Icons.apps,
                                              size: 22,
                                              color: p.accent,
                                            ),
                                            const SizedBox(width: 14),
                                          ],
                                          Expanded(
                                            child: Text(
                                              k.isEmpty
                                                  ? 'Default for all apps'
                                                  : label(k),
                                              style: TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w500,
                                                color: p.ink,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            k.isEmpty
                                                ? limitText(limit)
                                                : custom
                                                ? limitText(limit)
                                                : k,
                                            style: TextStyle(
                                              fontSize: 13,
                                              color: custom
                                                  ? p.accent
                                                  : p.muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (choice != null && mounted) {
      editLimit(choice);
    }
  }

  TextStyle get _headingStyle => TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.w600,
    color: context.palette.ink,
  );

  Widget _note(String text, {EdgeInsetsGeometry? margin}) => Padding(
    padding: margin ?? const EdgeInsets.only(top: 6, bottom: 10),
    child: Text(
      text,
      style: TextStyle(fontSize: 15, height: 1.4, color: context.palette.muted),
    ),
  );

  List<Widget> _buildDashboard() {
    final p = context.palette;
    final data = report;
    final rows = data?.apps.entries.toList() ?? [];
    rows.sort((a, b) => b.value.compareTo(a.value));
    final combined = data?.combined ?? 0;
    final total = data?.elapsed ?? 0;
    final last = data?.last;
    final colors = assignAppColors(rows.map((e) => e.key));
    final isToday = day == dateKey(DateTime.now());

    return [
      // Dismissible Break Reminder Alert Banner (matching Dashboard.xaml lines 89-91)
      if (alertMessage.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: p.tint,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  alertMessage,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: p.ink,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              TintedBtn(
                onPressed: () => setState(() {
                  dismissedAlert = alertMessage;
                  alertMessage = '';
                }),
                neutral: true,
                text: 'Dismiss',
              ),
            ],
          ),
        ),

      // Date navigation & range dropdown toolbar (matching Dashboard.xaml lines 92-106)
      Wrap(
        spacing: 6,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TintedBtn(
                tooltip: 'Previous day',
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                onPressed:
                    busy ||
                        DateTime.parse(day).difference(DateTime(2000)).inDays <
                            span
                    ? null
                    : () => shiftDay(-1),
                child: const Text('‹', style: TextStyle(fontSize: 19)),
              ),
              const SizedBox(width: 5),
              TintedBtn(
                tooltip: 'Next day',
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                onPressed: busy || isToday ? null : () => shiftDay(1),
                child: const Text('›', style: TextStyle(fontSize: 19)),
              ),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TintedBtn(
                onPressed: busy ? null : () => changeRange(1, null),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                text: 'Today',
              ),
              const SizedBox(width: 6),
              PopupMenuButton<int>(
                enabled: !busy,
                color: p.menuFill,
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                  side: BorderSide(color: p.accent, width: 1),
                ),
                onSelected: (n) {
                  if (n == 0) {
                    customDates();
                  } else {
                    changeRange(n, isToday ? null : fixed);
                  }
                },
                initialValue: customRange ? 0 : span,
                itemBuilder: (_) => [
                  for (final n in [1, 7, 30, 0])
                    PopupMenuItem(
                      value: n,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: n == (customRange ? 0 : span)
                              ? p.tint
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          n == 0
                              ? 'Custom…'
                              : n == 1
                              ? 'Day'
                              : '$n days',
                          style: TextStyle(
                            color: p.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
                child: Container(
                  constraints: const BoxConstraints(minWidth: 128),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: p.tint,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        customRange
                            ? 'Custom'
                            : span == 1
                            ? 'Day'
                            : '$span days',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.expand_more, size: 19, color: p.accent),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
      const SizedBox(height: 8),
      InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: busy
            ? null
            : customRange
            ? customDates
            : pickDay,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.calendar_today_outlined, size: 15, color: p.muted),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  formatDateRange(day, span),
                  style: TextStyle(
                    fontSize: 15,
                    color: p.ink,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),

      // Evergreen Hero Screen Time Banner (matching Dashboard.xaml lines 107-111)
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppPalette.heroBg,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SYNCED PCS   /   SCREEN TIME',
              style: TextStyle(
                color: AppPalette.heroEyebrow,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: 1.0,
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: enter(
                period,
                Text(
                  !signed
                      ? '—'
                      : data == null
                      ? (busy ? 'Syncing…' : '—')
                      : duration(total),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 44,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              !signed
                  ? 'Sign in to view activity uploaded from Windows'
                  : last == null
                  ? 'Waiting for your first PC upload'
                  : 'Last upload  ·  ${formatClockTime(last)}',
              style: const TextStyle(color: AppPalette.heroBody, fontSize: 15),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),

      // Status strip (matching Dashboard.xaml line 112)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 15,
                  color: offline && signed ? p.warning : p.ink,
                ),
              ),
            ),
            if (signed)
              TintedBtn(
                onPressed: busy ? null : () => load(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh, size: 17, color: p.accent),
                    const SizedBox(width: 5),
                    const Text('Refresh'),
                  ],
                ),
              ),
          ],
        ),
      ),

      // App time breakdown Card (matching Dashboard.xaml lines 113-118)
      DesktopCard(
        children: [
          Text('App time breakdown', style: _headingStyle),
          _note('Share of combined app time, including overlap'),
          const SizedBox(height: 4),
          SegmentedBar(rows: rows, colors: colors, combined: combined),
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 18,
              runSpacing: 10,
              children: [
                for (final row in rows)
                  Tooltip(
                    triggerMode: TooltipTriggerMode.tap,
                    message:
                        '${label(row.key)}  ·  ${duration(row.value)}  ·  '
                        '${row.value * 200 < combined ? '<1%' : '${(100 * row.value / combined).toStringAsFixed(1)}%'}',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: colors[row.key],
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            label(row.key),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                              color: p.ink,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          row.value * 200 < combined
                              ? '<1%'
                              : '${(100 * row.value / combined).round()}%',
                          style: TextStyle(fontSize: 15, color: p.muted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),

      // Applications Card (matching Dashboard.xaml lines 119-122)
      DesktopCard(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Applications',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              TintedBtn(
                onPressed: () => showPage(AppPage.reminders),
                text: 'Break reminders',
              ),
            ],
          ),
          _note(
            'Overlapping apps each count time. The total counts each second once.',
          ),
          if (!signed) ...[
            const SizedBox(height: 6),
            Text(
              'Connect to your ScreenTracker account to view PC app totals.',
              style: TextStyle(fontSize: 15, color: p.ink),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                PrimaryBtn(
                  label: 'Sign in',
                  onPressed: () => showPage(AppPage.login),
                ),
                TintedBtn(
                  text: 'Create account',
                  onPressed: () => showPage(AppPage.register),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                ),
              ],
            ),
          ] else if (data != null && rows.isEmpty)
            Text(
              'No application activity for this period.',
              style: TextStyle(fontSize: 15, color: p.ink),
            )
          else
            for (final row in rows) ...[
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  showPage(AppPage.reminders);
                  editLimit(row.key);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          AppBadge(
                            appKey: row.key,
                            color: colors[row.key]!,
                            size: 32,
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  label(row.key),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Daily reminder · ${limitText(rules[row.key] ?? rules[''] ?? 120)}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            duration(row.value),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: total == 0
                              ? 0
                              : (row.value / total).clamp(0.0, 1.0),
                          color: colors[row.key],
                          backgroundColor: p.track,
                          minHeight: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
        ],
      ),
    ];
  }

  List<Widget> _buildReminders() {
    final p = context.palette;
    final key = selectedApp;
    final customEntries = rules.entries.where((e) => e.key.isNotEmpty).toList()
      ..sort(
        (a, b) =>
            label(a.key).toLowerCase().compareTo(label(b.key).toLowerCase()),
      );

    return [
      DesktopCard(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Default time limit', style: _headingStyle),
                    const SizedBox(height: 6),
                    Text(
                      limitText(rules[''] ?? 120),
                      style: TextStyle(
                        color: p.accent,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              TintedBtn(
                text: 'Edit',
                onPressed: busy ? null : () => editLimit(''),
              ),
            ],
          ),
        ],
      ),
      if (editingLimit)
        DesktopCard(
          children: [
            Text(
              key.isEmpty ? 'Edit default limit' : label(key),
              style: _headingStyle,
            ),
            const SizedBox(height: 14),
            DesktopCheckbox(
              value: enabled,
              label: 'Notify me after',
              onChanged: busy ? null : (v) => setState(() => enabled = v),
            ),
            const SizedBox(height: 10),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                TimeField(
                  controller: hours,
                  enabled: enabled && !busy,
                  semanticLabel: 'Hours',
                ),
                Text('hours', style: TextStyle(fontSize: 16, color: p.ink)),
                const SizedBox(width: 8),
                TimeField(
                  controller: minutes,
                  enabled: enabled && !busy,
                  semanticLabel: 'Minutes',
                ),
                Text('minutes', style: TextStyle(fontSize: 16, color: p.ink)),
              ],
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                PrimaryBtn(
                  label: 'Save reminder',
                  onPressed: busy ? null : () => saveLimit(),
                ),
                TintedBtn(
                  text: 'Cancel',
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          editingLimit = false;
                          reminderResult = '';
                        }),
                ),
              ],
            ),
            if (reminderResult.isNotEmpty) _note(reminderResult),
          ],
        ),
      DesktopCard(
        children: [
          Text('App limits', style: _headingStyle),
          _note(
            'Deleting a limit restores the default for that app. Your usage history stays intact.',
          ),
          if (!editingLimit && reminderResult.isNotEmpty) _note(reminderResult),
          if (customEntries.isEmpty) _note('No custom limits yet.'),
          for (final e in customEntries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      AppBadge(
                        appKey: e.key,
                        color: baseAppColor(e.key),
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label(e.key),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 17,
                            color: p.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        limitText(e.value),
                        style: TextStyle(fontSize: 16, color: p.accent),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 8,
                      children: [
                        TintedBtn(
                          text: 'Edit',
                          onPressed: busy ? null : () => editLimit(e.key),
                        ),
                        TintedBtn(
                          text: 'Delete',
                          neutral: true,
                          onPressed: busy
                              ? null
                              : () {
                                  selectApp(e.key);
                                  saveLimit(reset: true);
                                },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (known.isNotEmpty)
                PrimaryBtn(
                  label: 'Choose application',
                  onPressed: busy ? null : chooseApp,
                ),
              TintedBtn(text: 'Add app', onPressed: busy ? null : addCustomApp),
            ],
          ),
        ],
      ),
      // Phone Notifications Card
      DesktopCard(
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Phone notifications', style: _headingStyle),
              ),
              Switch(
                value: notify,
                activeThumbColor: Colors.white,
                activeTrackColor: AppPalette.checkGreen,
                onChanged: busy ? null : toggleNotifications,
              ),
            ],
          ),
          _note(
            'Get reminders 10 minutes before a limit, at the limit and every 15 minutes of extra synced PC use. Limits of 10 minutes or less skip the early warning. Android checks periodically in the background, so alerts can arrive slightly late. Reminders never close an app.',
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildProfile() {
    final p = context.palette;
    final guest = !signed;
    final syncLine = guest
        ? 'Sign in to fetch activity.'
        : lastRefreshed == null
        ? status
        : '$status · Last checked ${formatClockTime(lastRefreshed!)}';

    return [
      DesktopCard(
        children: [
          Text(guest ? 'Local profile' : signedEmail, style: _headingStyle),
          _note(
            guest
                ? 'Sign in to sync your activity, or create an account to use across Windows and Android.'
                : 'Signing out disconnects this phone from your account. Your synced history stays in your account.',
          ),
          const SizedBox(height: 6),
          if (guest)
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                PrimaryBtn(
                  label: 'Sign in',
                  onPressed: () => showPage(AppPage.login),
                ),
                TintedBtn(
                  text: 'Create account',
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  onPressed: () => showPage(AppPage.register),
                ),
              ],
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: TintedBtn(
                text: 'Sign out',
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                onPressed: busy ? null : () => load('logout'),
              ),
            ),
          if (accountMessage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                accountMessage,
                style: TextStyle(fontSize: 15, color: p.warning),
              ),
            ),
        ],
      ),
      DesktopCard(
        children: [
          Text('This device', style: _headingStyle),
          const SizedBox(height: 10),
          Text(
            'Android companion',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          _note(syncLine),
          _note(
            'Reports combine all PCs signed in to your account. This app never tracks phone usage.',
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildAuth() {
    final p = context.palette;
    final create = page == AppPage.register;

    return [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 490),
          child: DesktopCard(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                create ? 'Create your ScreenTracker account' : 'Welcome back',
                style: _headingStyle,
              ),
              const SizedBox(height: 6),
              Text(
                'Email address',
                style: TextStyle(fontSize: 16, color: p.ink),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: email,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                autofillHints: const [AutofillHints.username],
                decoration: const InputDecoration(hintText: 'you@example.com'),
              ),
              const SizedBox(height: 14),
              Text('Password', style: TextStyle(fontSize: 16, color: p.ink)),
              const SizedBox(height: 6),
              TextField(
                controller: password,
                enabled: !busy,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: false,
                smartQuotesType: SmartQuotesType.disabled,
                smartDashesType: SmartDashesType.disabled,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => load(create ? 'register' : 'login'),
                decoration: InputDecoration(
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => obscure = !obscure),
                    icon: Icon(
                      obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: p.muted,
                    ),
                  ),
                ),
              ),
              if (create) _note('Use at least 10 characters.'),
              if (authError.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: Text(
                    authError,
                    style: TextStyle(fontSize: 15, color: p.warning),
                  ),
                ),
              const SizedBox(height: 16),
              PrimaryBtn(
                label: create ? 'Create account' : 'Sign in',
                expand: true,
                onPressed: busy
                    ? null
                    : () => load(create ? 'register' : 'login'),
              ),
              const SizedBox(height: 8),
              TintedBtn(
                neutral: true,
                onPressed: busy
                    ? null
                    : () => showPage(create ? AppPage.login : AppPage.register),
                text: create
                    ? 'Already have an account? Sign in'
                    : 'New to ScreenTracker? Create account',
              ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildSettings() {
    final p = context.palette;

    return [
      DesktopCard(
        children: [
          Text('Tracking and notifications', style: _headingStyle),
          const SizedBox(height: 10),
          DesktopCheckbox(
            value: autoRefresh,
            label: 'Auto-refresh every 30 seconds while open',
            onChanged: toggleAutoRefresh,
          ),
          const SizedBox(height: 6),
          DesktopCheckbox(
            value: notify,
            label: 'Send Android notifications for break reminders',
            onChanged: busy ? null : toggleNotifications,
          ),
          _note(
            'Closing or minimizing the app keeps break reminder checks scheduled when notifications are enabled.',
          ),
          const Divider(height: 24),
          Text(
            'Appearance',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 10),
          SegmentedButton<ThemeMode>(
            showSelectedIcon: false,
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return p.tint;
                return p.canvas;
              }),
              foregroundColor: WidgetStateProperty.resolveWith((states) {
                if (states.contains(WidgetState.selected)) return p.accent;
                return p.ink;
              }),
              side: WidgetStatePropertyAll(BorderSide(color: p.track)),
            ),
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
              ButtonSegment(value: ThemeMode.light, label: Text('Light')),
              ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
            ],
            selected: {widget.mode},
            onSelectionChanged: (s) => widget.onTheme(s.first),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildAbout() {
    return [
      DesktopCard(
        color: AppPalette.heroBg,
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset('assets/icon.png', width: 48, height: 48),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ScreenTracker',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Android companion   ·   Version $appVersion',
                      style: TextStyle(
                        color: AppPalette.heroVersion,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      DesktopCard(
        children: [
          Text('How time is counted', style: _headingStyle),
          _note(
            'Every open app counts, even behind another window. Minimize or close all windows of an app to stop its timer. Multiple windows of one app count once. Tracking continues during inactivity while Windows is awake.',
          ),
          const SizedBox(height: 8),
          Text('Data and privacy', style: _headingStyle),
          _note(
            'ScreenTracker stores app names, dates and durations in your account. It does not record window titles, keystrokes or screenshots. Windows sends usage and a device identifier about every 30 seconds. This mobile app reads those totals and never tracks phone usage.',
          ),
        ],
      ),
    ];
  }

  List<Widget> _currentContent() {
    switch (page) {
      case AppPage.dashboard:
        return _buildDashboard();
      case AppPage.reminders:
        return _buildReminders();
      case AppPage.profile:
        return _buildProfile();
      case AppPage.settings:
        return _buildSettings();
      case AppPage.about:
        return _buildAbout();
      case AppPage.login:
      case AppPage.register:
        return _buildAuth();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final showTopAccountButton = !page.isAuth && page != AppPage.profile;

    final sidebar = SidebarContent(
      current: page,
      signed: signed,
      offline: offline,
      identity: signed ? signedEmail : 'Local profile',
      isDark: isDark,
      onNavigate: (next) => showPage(next, closeDrawer: !wide),
      onToggleTheme: () =>
          widget.onTheme(isDark ? ThemeMode.light : ThemeMode.dark),
    );

    final mainColumn = Column(
      children: [
        // Top header bar (matching Dashboard.xaml lines 82-85)
        SafeArea(
          bottom: false,
          left: !wide,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              wide ? 26 : 12,
              16,
              wide ? 26 : 16,
              12,
            ),
            child: Row(
              children: [
                if (!wide) ...[
                  IconButton(
                    tooltip: 'Open navigation menu',
                    onPressed: () => scaffoldKey.currentState?.openDrawer(),
                    icon: Icon(Icons.menu, color: p.ink, size: 26),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    page.title,
                    style: TextStyle(
                      fontSize: wide ? 30 : 25,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (showTopAccountButton)
                  PrimaryBtn(
                    label: signed ? 'My profile' : 'Sign in',
                    onPressed: () =>
                        showPage(signed ? AppPage.profile : AppPage.login),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: 3,
          child: busy
              ? LinearProgressIndicator(
                  color: AppPalette.checkGreen,
                  backgroundColor: p.track,
                )
              : null,
        ),
        Expanded(
          child: RefreshIndicator(
            color: AppPalette.checkGreen,
            backgroundColor: p.surface,
            onRefresh: () async {
              if (signed && page == AppPage.dashboard) await load();
            },
            child: enter(
              page,
              ListView(
                controller: scroll,
                key: ValueKey(page),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(
                  wide ? 26 : 16,
                  10,
                  wide ? 26 : 16,
                  28,
                ),
                children: _currentContent(),
              ),
            ),
          ),
        ),
      ],
    );

    return Scaffold(
      key: scaffoldKey,
      backgroundColor: p.canvas,
      drawer: wide ? null : Drawer(child: sidebar),
      body: wide
          ? Row(
              children: [
                sidebar,
                Container(width: 1, color: p.track),
                Expanded(child: mainColumn),
              ],
            )
          : mainColumn,
    );
  }
}
