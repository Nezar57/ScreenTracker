import 'package:material_ui/material_ui.dart';

import 'sync.dart';
import 'theme.dart';

enum AppPage {
  dashboard('Dashboard', Icons.home_outlined),
  reminders('Break reminders', Icons.alarm_outlined),
  profile('Profile', Icons.person_outline),
  settings('Settings', Icons.settings_outlined),
  about('About', Icons.info_outline),
  login('Sign in', Icons.login),
  register('Create account', Icons.person_add_outlined);

  final String title;
  final IconData icon;
  const AppPage(this.title, this.icon);

  bool get isAuth => this == AppPage.login || this == AppPage.register;

  static const navItems = [
    AppPage.dashboard,
    AppPage.reminders,
    AppPage.profile,
    AppPage.settings,
    AppPage.about,
  ];
}

class DesktopCard extends StatelessWidget {
  final List<Widget> children;
  final Color? color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double bottomMargin;

  const DesktopCard({
    super.key,
    required this.children,
    this.color,
    this.padding = const EdgeInsets.all(20),
    this.radius = 18,
    this.bottomMargin = 16,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      margin: EdgeInsets.only(bottom: bottomMargin),
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? p.surface,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class PrimaryBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool expand;
  final EdgeInsetsGeometry padding;

  const PrimaryBtn({
    super.key,
    required this.label,
    required this.onPressed,
    this.expand = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
  });

  @override
  Widget build(BuildContext context) {
    final btn = ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: AppPalette.primaryButton,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppPalette.primaryButton.withValues(
          alpha: 0.48,
        ),
        disabledForegroundColor: Colors.white70,
        elevation: 0,
        shadowColor: Colors.transparent,
        padding: padding,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      child: Text(label),
    );
    return expand ? SizedBox(width: double.infinity, child: btn) : btn;
  }
}

class TintedBtn extends StatelessWidget {
  final String? text;
  final Widget? child;
  final VoidCallback? onPressed;
  final EdgeInsetsGeometry padding;
  final String? tooltip;
  final bool neutral;
  final double radius;

  const TintedBtn({
    super.key,
    this.text,
    this.child,
    required this.onPressed,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    this.tooltip,
    this.neutral = false,
    this.radius = 9,
  }) : assert(text != null || child != null);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bg = neutral ? p.surface : p.tint;
    final fg = p.accent;
    Widget content = TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: bg.withValues(alpha: 0.55),
        disabledForegroundColor: fg.withValues(alpha: 0.45),
        padding: padding,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      child: child ?? Text(text!),
    );
    if (tooltip != null) {
      content = Tooltip(message: tooltip!, child: content);
    }
    return content;
  }
}

/// Custom checkbox matching desktop/Dashboard.xaml lines 25-44.
class DesktopCheckbox extends StatelessWidget {
  final bool value;
  final String label;
  final ValueChanged<bool>? onChanged;

  const DesktopCheckbox({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final enabled = onChanged != null;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: enabled ? () => onChanged!(!value) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Opacity(
          opacity: enabled ? 1 : 0.55,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 23,
                height: 23,
                decoration: BoxDecoration(
                  color: value ? AppPalette.checkGreen : p.canvas,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: value ? AppPalette.checkGreen : p.muted,
                    width: 1.5,
                  ),
                ),
                child: value
                    ? const Icon(Icons.check, size: 16, color: Colors.white)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(fontSize: 16, color: p.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rounded numeric time input matching desktop TimeField style.
class TimeField extends StatelessWidget {
  final TextEditingController controller;
  final bool enabled;
  final String semanticLabel;

  const TimeField({
    super.key,
    required this.controller,
    required this.enabled,
    required this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: SizedBox(
        width: 82,
        height: 52,
        child: Semantics(
          label: semanticLabel,
          child: TextField(
            controller: controller,
            enabled: enabled,
            maxLength: 2,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: p.accent,
            ),
            cursorColor: p.accent,
            decoration: InputDecoration(
              counterText: '',
              filled: true,
              fillColor: p.tint,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 10,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: p.track, width: 2),
              ),
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: p.track, width: 2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
                borderSide: BorderSide(color: p.accent, width: 2),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Crisp rounded app badge for synced PC application names.
class AppBadge extends StatelessWidget {
  final String appKey;
  final Color color;
  final double size;

  const AppBadge({
    super.key,
    required this.appKey,
    required this.color,
    this.size = 30,
  });

  IconData? _knownIcon(String key) {
    switch (key.toLowerCase()) {
      case 'msedge':
      case 'chrome':
      case 'firefox':
        return Icons.public;
      case 'file explorer':
        return Icons.folder_outlined;
      case 'code':
        return Icons.code;
      case 'chatgpt':
        return Icons.chat_bubble_outline;
      case 'screentracker':
        return Icons.monitor_heart_outlined;
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = label(appKey).trim();
    final icon = _knownIcon(appKey);
    final letter = name.isEmpty ? '?' : name[0].toUpperCase();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
      ),
      child: appKey.toLowerCase() == 'screentracker'
          ? ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/icon.png',
                width: size * 0.85,
                height: size * 0.85,
              ),
            )
          : icon != null
          ? Icon(icon, size: size * 0.58, color: color)
          : Text(
              letter,
              style: TextStyle(
                color: color,
                fontWeight: FontWeight.w700,
                fontSize: size * 0.48,
              ),
            ),
    );
  }
}

class SegmentedBar extends StatelessWidget {
  final List<MapEntry<String, int>> rows;
  final Map<String, Color> colors;
  final int combined;

  const SegmentedBar({
    super.key,
    required this.rows,
    required this.colors,
    required this.combined,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (rows.isEmpty || combined <= 0) {
      return Container(
        height: 28,
        decoration: BoxDecoration(
          color: p.track,
          borderRadius: BorderRadius.circular(14),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(
        height: 28,
        child: Row(
          children: [
            for (final row in rows)
              Expanded(
                flex: row.value,
                child: Tooltip(
                  triggerMode: TooltipTriggerMode.tap,
                  message:
                      '${label(row.key)}  ·  ${duration(row.value)}  ·  '
                      '${row.value * 200 < combined ? '<1%' : '${(100 * row.value / combined).toStringAsFixed(1)}%'}',
                  child: ColoredBox(
                    color: colors[row.key]!,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shared sidebar matching desktop/Dashboard.xaml lines 64-80.
class SidebarContent extends StatelessWidget {
  final AppPage current;
  final bool signed;
  final bool offline;
  final String identity;
  final bool isDark;
  final ValueChanged<AppPage> onNavigate;
  final VoidCallback onToggleTheme;

  const SidebarContent({
    super.key,
    required this.current,
    required this.signed,
    required this.offline,
    required this.identity,
    required this.isDark,
    required this.onNavigate,
    required this.onToggleTheme,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final activeNav = current.isAuth ? AppPage.profile : current;
    final statusLabel = !signed
        ? '●  Local profile'
        : offline
        ? '●  Offline'
        : '●  Synced';
    final statusColor = offline && signed ? p.warning : p.accent;

    return Container(
      width: 268,
      color: p.surface,
      padding: const EdgeInsets.fromLTRB(13, 22, 13, 16),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 2, 0, 28),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.asset(
                      'assets/icon.png',
                      width: 30,
                      height: 30,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'ScreenTracker',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            for (final item in AppPage.navItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Material(
                  color: item == activeNav ? p.tint : p.surface,
                  borderRadius: BorderRadius.circular(9),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    hoverColor: p.tint,
                    onTap: () => onNavigate(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            item.icon,
                            size: 21,
                            color: p.accent,
                          ),
                          const SizedBox(width: 13),
                          Expanded(
                            child: Text(
                              item.title,
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: p.accent,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TintedBtn(
                    onPressed: onToggleTheme,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    tooltip: 'Switch light and dark modes',
                    text: isDark ? '☀  Light mode' : '☾  Dark mode',
                  ),
                  const SizedBox(height: 16),
                  Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    identity,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: p.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
