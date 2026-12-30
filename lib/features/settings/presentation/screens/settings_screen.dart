import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/appearance_settings.dart';
import '../../../app_lock/presentation/providers/app_lock_provider.dart';
import '../providers/settings_provider.dart';

/// Shown in the Settings header and About section.
/// Keep in step with `version:` in pubspec.yaml (1.2.0+15).
const String appVersionLabel = '1.2.0';

/// Settings: profile-style header, then grouped sections —
/// Notifications, Security, Data, About.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reminders = ref.watch(savingsReminderSettingsProvider);
    final lock = ref.watch(appLockProvider).settings;
    final appearance = ref.watch(appearanceProvider);

    final status = reminders.when(
      data: (settings) => settings.enabled
          ? context.tr(
              'On, every day at ${settings.timeLabel}',
              'চালু, প্রতিদিন ${settings.timeLabel}',
            )
          : context.tr('Off', 'বন্ধ'),
      loading: () => '...',
      error: (_, _) => context.tr('Could not load', 'লোড করা যায়নি'),
    );

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Settings', 'সেটিংস'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          const _ProfileHeader(),
          const SizedBox(height: 24),
          _Section(
            title: context.tr('Appearance', 'চেহারা'),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Text(
                  context.tr('Theme', 'থিম'),
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final choice in AppThemeChoice.values)
                      _ThemeChip(
                        choice: choice,
                        selected: appearance.theme == choice,
                        onTap: () => ref
                            .read(appearanceProvider.notifier)
                            .setTheme(choice),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, indent: 72),
              _SettingsTile(
                icon: Icons.language_outlined,
                iconColor: const Color(0xFF0F766E),
                title: context.tr('Language', 'ভাষা'),
                subtitle: appearance.language == AppLanguage.bn
                    ? 'বাংলা'
                    : 'English',
                onTap: () => ref
                    .read(appearanceProvider.notifier)
                    .setLanguage(
                      appearance.language == AppLanguage.bn
                          ? AppLanguage.en
                          : AppLanguage.bn,
                    ),
              ),
            ],
          ),
          _Section(
            title: context.tr('Notifications', 'নোটিফিকেশন'),
            children: [
              _SettingsTile(
                icon: Icons.notifications_outlined,
                iconColor: const Color(0xFFB45309),
                title: context.tr(
                  'Savings reminders',
                  'সঞ্চয়ের মনে করিয়ে দেওয়া',
                ),
                subtitle: status,
                onTap: () => context.push(AppRoutes.savingsReminderSettings),
              ),
            ],
          ),
          _Section(
            title: context.tr('Security', 'নিরাপত্তা'),
            children: [
              _SettingsTile(
                icon: Icons.lock_outline,
                iconColor: const Color(0xFF0F766E),
                title: context.tr('App lock', 'অ্যাপ লক'),
                subtitle: lock.lockArmed
                    ? context.tr(
                        'On${lock.biometricEnabled ? ' (PIN + fingerprint)' : ' (PIN)'}',
                        'চালু${lock.biometricEnabled ? ' (PIN + ফিঙ্গারপ্রিন্ট)' : ' (PIN)'}',
                      )
                    : context.tr(
                        'Off — PIN + fingerprint',
                        'বন্ধ — PIN + ফিঙ্গারপ্রিন্ট',
                      ),
                onTap: () => context.push(AppRoutes.appLock),
              ),
            ],
          ),
          _Section(
            title: context.tr('Data', 'ডাটা'),
            children: [
              _SettingsTile(
                icon: Icons.backup_outlined,
                iconColor: const Color(0xFF1D4ED8),
                title: context.tr('Backup', 'ব্যাকআপ'),
                subtitle: context.tr(
                  'Export or restore all your data',
                  'সব ডাটা রপ্তানি বা ফিরিয়ে আনুন',
                ),
                onTap: () => context.push(AppRoutes.backup),
              ),
            ],
          ),
          _Section(
            title: context.tr('About', 'সম্পর্কে'),
            children: [
              _SettingsTile(
                icon: Icons.info_outline,
                iconColor: const Color(0xFF6D28D9),
                title: 'My Life OS',
                subtitle: context.tr(
                  'Version $appVersionLabel',
                  'সংস্করণ $appVersionLabel',
                ),
              ),
              _SettingsTile(
                icon: Icons.cloud_off_outlined,
                iconColor: const Color(0xFF475569),
                title: context.tr('Works offline', 'অফলাইনে চলে'),
                subtitle: context.tr(
                  'Your data stays on this phone',
                  'আপনার ডাটা এই ফোনেই থাকে',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Top header in the style of a profile card: logo mark, app name,
/// version. No account — this app is personal and offline.
class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF142952), Color(0xFF0F766E)],
                ),
              ),
              child: const Icon(
                Icons.home_rounded,
                size: 42,
                color: Color(0xFFF5C542),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'My Life OS',
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.tr(
                'Version $appVersionLabel',
                'সংস্করণ $appVersionLabel',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A titled group of settings rows inside one card.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 72),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One big, easy-to-tap settings row with a coloured icon chip.
/// Rows without [onTap] are information only (About section).
class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      minTileHeight: 68,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor),
      ),
      title: Text(
        title,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(subtitle),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

/// One theme choice: colour dot + name, ring when selected.
class _ThemeChip extends StatelessWidget {
  const _ThemeChip({
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final AppThemeChoice choice;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (color, label) = switch (choice) {
      AppThemeChoice.green => (
        const Color(0xFF0F766E),
        context.tr('Green', 'সবুজ'),
      ),
      AppThemeChoice.blue => (
        const Color(0xFF1D4ED8),
        context.tr('Blue', 'নীল'),
      ),
      AppThemeChoice.gold => (
        const Color(0xFFB45309),
        context.tr('Gold', 'সোনালি'),
      ),
      AppThemeChoice.dark => (
        const Color(0xFF142952),
        context.tr('Dark', 'ডার্ক'),
      ),
    };
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(24),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: selected
                ? theme.colorScheme.primary
                : theme.colorScheme.outlineVariant,
            width: selected ? 2 : 1,
          ),
          color: selected
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.surface,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (selected) ...[
              const SizedBox(width: 6),
              Icon(Icons.check, size: 18, color: theme.colorScheme.primary),
            ],
          ],
        ),
      ),
    );
  }
}
