import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controllers/settings_controller.dart';
import '../../core/routes.dart';
import '../../core/web_style.dart';
import '../../services/discord_service.dart';
import '../../views/web/web_nav_intent.dart';
import '../../views/web/web_stats_widgets.dart' show compactNumber;
import '../../widgets/web/web_ui.dart';

// Tab **Settings** — General, Appearance, Account, Security, Billing.
// Semua data berasal dari SettingsController / DiscordService.
class WebSettingsView extends StatefulWidget {
  const WebSettingsView({super.key});

  @override
  State<WebSettingsView> createState() => _WebSettingsViewState();
}

class _WebSettingsViewState extends State<WebSettingsView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Get.isRegistered<DiscordService>()) {
        Get.find<DiscordService>().loadSessionAndAccess();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = Get.find<SettingsController>();
    return WebPage(
      eyebrow: 'Preferences',
      title: 'Settings',
      subtitle: 'General, appearance, account and security.',
      child: Obx(() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          WebSection(
            title: 'General',
            subtitle: 'Core behavior toggles.',
            child: WebCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ThemeModeRow(
                    value: s.themeMode.value,
                    onChanged: (m) async => await s.setThemeMode(m),
                  ),
                  _FontSizeRow(
                    value: s.fontScale.value,
                    onChanged: (v) async => await s.setFontScale(v),
                  ),
                  _HapticsRow(
                    value: s.hapticsEnabled.value,
                    onChanged: (v) async => await s.setHapticsEnabled(v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: WebSpace.section),
          WebSection(
            title: 'Appearance',
            subtitle: 'Visual identity.',
            child: WebCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ThemeModeRow(
                    value: s.themeMode.value,
                    onChanged: (m) async => await s.setThemeMode(m),
                  ),
                  _FontSizeRow(
                    value: s.fontScale.value,
                    onChanged: (v) async => await s.setFontScale(v),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: WebSpace.section),
          WebSection(
            title: 'Account',
            subtitle: 'Your Discord account data.',
            child: WebAccountCard(),
          ),
          const SizedBox(height: WebSpace.section),
          WebSection(
            title: 'Security',
            subtitle: 'API keys are stored locally and tied to your account.',
            child: WebCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Create an API key from the API tab to use the gateway '
                    'from other tools.',
                    style: WebTokens.of(context).bodyMuted,
                  ),
                  const SizedBox(height: WebSpace.md),
                  Align(
                    alignment: Alignment.centerRight,
                    child: WebButton(
                      label: 'Open API',
                      icon: Icons.vpn_key_outlined,
                      kind: WebButtonKind.secondary,
                      onPressed: () => WebNavIntent.go(3),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: WebSpace.section),
          WebSection(
            title: 'Billing',
            subtitle: 'Plans and orders.',
            child: WebCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Compare plans and manage your orders from the Pricing tab.',
                    style: WebTokens.of(context).bodyMuted,
                  ),
                  const SizedBox(height: WebSpace.md),
                  Align(
                    alignment: Alignment.centerRight,
                    child: WebButton(
                      label: 'Open Pricing',
                      icon: Icons.sell_rounded,
                      kind: WebButtonKind.secondary,
                      onPressed: () => WebNavIntent.go(5),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: WebSpace.section),
          WebSection(
            title: 'About',
            subtitle: 'Product information and built-in pages.',
            child: WebCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WebKeyValue(
                    label: 'Application',
                    value: 'PiercingBlow AI Platform',
                  ),
                  WebKeyValue(
                    label: 'Version',
                    value: s.appVersion.value.isEmpty
                        ? '—'
                        : 'v${s.appVersion.value}',
                  ),
                  const SizedBox(height: WebSpace.md),
                  Wrap(
                    spacing: WebSpace.sm,
                    runSpacing: WebSpace.sm,
                    children: [
                      WebButton(
                        label: 'Portfolio',
                        icon: Icons.person_outline_rounded,
                        kind: WebButtonKind.secondary,
                        compact: true,
                        onPressed: () => Get.toNamed(AppRoutes.portfolio),
                      ),
                      WebButton(
                        label: 'Logs',
                        icon: Icons.article_outlined,
                        kind: WebButtonKind.secondary,
                        compact: true,
                        onPressed: () => Get.toNamed(AppRoutes.log),
                      ),
                      WebButton(
                        label: 'Phone cluster',
                        icon: Icons.hub_outlined,
                        kind: WebButtonKind.secondary,
                        compact: true,
                        onPressed: () => Get.toNamed(AppRoutes.cluster),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      )),
    );
  }
}

class _ThemeModeRow extends StatelessWidget {
  const _ThemeModeRow({required this.value, required this.onChanged});

  final ThemeMode value;
  final Future<void> Function(ThemeMode) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final options = <String, ThemeMode>{
      'Dark': ThemeMode.dark,
      'Light': ThemeMode.light,
      'System': ThemeMode.system,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Theme mode', style: t.title),
        const SizedBox(height: WebSpace.md),
        Wrap(
          spacing: WebSpace.sm,
          runSpacing: WebSpace.sm,
          children: [
            for (final e in options.entries)
              _OptionChip(
                label: e.key,
                selected: value == e.value,
                onTap: () => onChanged(e.value),
              ),
          ],
        ),
      ],
    );
  }
}

class _FontSizeRow extends StatelessWidget {
  const _FontSizeRow({required this.value, required this.onChanged});

  final double value;
  final Future<void> Function(double) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Font scale', style: t.title),
        const SizedBox(height: WebSpace.md),
        Text(
          '${value.toStringAsFixed(1)}×',
          style: t.title.copyWith(color: t.text),
        ),
        SliderTheme(
          data: SliderThemeData(
            activeTrackColor: t.accent,
            inactiveTrackColor: t.surfaceAlt,
            thumbColor: t.accent,
            overlayColor: t.accentSoft,
          ),
          child: Slider(
            value: value.clamp(0.8, 1.5).toDouble(),
            min: 0.8,
            max: 1.5,
            onChanged: (v) => onChanged(v),
          ),
        ),
      ],
    );
  }
}

class _HapticsRow extends StatelessWidget {
  const _HapticsRow({required this.value, required this.onChanged});

  final bool value;
  final Future<void> Function(bool) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Haptic feedback', style: t.title),
        const SizedBox(height: WebSpace.md),
        Row(
          children: [
            Expanded(
              child: Text(
                'Vibrate on selection taps (web has no haptic hardware).',
                style: t.bodyMuted,
              ),
            ),
            Switch(
              value: value,
              onChanged: (v) => onChanged(v),
              activeColor: t.accent,
            ),
          ],
        ),
      ],
    );
  }
}

class _OptionChip extends StatelessWidget {
  const _OptionChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Material(
      color: selected ? t.accentSoft : Colors.transparent,
      borderRadius: WebRadius.pill,
      child: InkWell(
        borderRadius: WebRadius.pill,
        onTap: onTap,
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: WebRadius.pill,
            border: Border.all(
                color: selected ? t.accent.withValues(alpha: 0.55) : t.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? t.accentText : t.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WebAccountCard extends StatelessWidget {
  const WebAccountCard();

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<DiscordService>()) {
      return const Padding(
        padding: EdgeInsets.only(bottom: WebSpace.md),
        child: Text('Not signed in.'),
      );
    }
    final ds = Get.find<DiscordService>();
    return Obx(() {
      final user = ds.sessionUser.value;
      final account = ds.sessionAccount.value;
      final tier = (ds.sessionTier.value.isNotEmpty
              ? ds.sessionTier.value
              : (account?.tier ?? 'free'))
          .toLowerCase();
      final maxTokens = Get.find<SettingsController>().maxTokenBalance;
      final usedTokens = Get.find<SettingsController>().tokenUsed.value;
      final credit = Get.find<SettingsController>().creditBalance.value;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _AccountRow(label: 'Username', value: user?.username ?? '—'),
          _AccountRow(label: 'Tier', value: tier.toUpperCase()),
          _AccountRow(
            label: 'Token used',
            value: '${compactNumber(usedTokens)} / ${compactNumber(maxTokens)}',
          ),
          _AccountRow(label: 'AI credit', value: '\$${credit.toStringAsFixed(2)}'),
          if (account?.status != null)
            _AccountRow(label: 'Status', value: account!.status),
          if ((account?.plan?.expiresAt ?? 0) > 0)
            _AccountRow(
              label: 'Plan expires',
              value: DateTime.fromMillisecondsSinceEpoch(account!.plan!.expiresAt)
                  .toString()
                  .substring(0, 10),
            ),
        ],
      );
    });
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          SizedBox(width: 128, child: Text(label, style: t.small)),
          const SizedBox(width: WebSpace.md),
          Expanded(child: Text(value, style: t.body)),
        ],
      ),
    );
  }
}
