import 'dart:convert';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../controllers/settings_controller.dart';
import '../services/dashboard_config_service.dart';
import '../services/discord_service.dart';
import '../core/ui.dart';
import '../core/routes.dart';
import '../widgets/account_info_sheet.dart';
import '../widgets/neon_app_icon.dart';
import '../widgets/home_empty_state.dart' show providerLabel;
import '../services/inference_service.dart';
import '../services/local_image_service.dart';
import '../services/update_service.dart';
import '../services/device_info_service.dart';
import '../services/device_info_native.dart'
    if (dart.library.html) '../services/device_info_web.dart' as platform_info;
import '../services/cluster_service.dart';

const _tabular = [FontFeature.tabularFigures()];

/// Sembunyikan baris log internal (`system_deb`, dll.) dari log pengguna.
/// Request sukses maupun gagal tetap tampil — hanya baris sistem yang buang.
bool _isVisibleUserLog(dynamic event) {
  final text = [
    event?.modelName,
    event?.modelId,
    event?.error,
    event?.mode,
  ].map((v) => v?.toString() ?? '').join(' ').toLowerCase();
  return !text.contains('system_deb') &&
      !text.contains('system-deb') &&
      !text.contains('system deb');
}

class SettingsView extends GetView<SettingsController> {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      appBar: appScreenBar(context, title: 'Settings'),
      body: Obx(() {
        final device = Get.find<DeviceInfoService>();
        final showUpdates =
            UpdateService.isSupported && Get.isRegistered<UpdateService>();
        final showDownloads =
            kIsWeb && Get.isRegistered<UpdateService>();
        return ListView(
          primary: false,
          padding: kPagePadding,
          children: [
            SectionHeader('settings.general'.tr,
                padding: EdgeInsets.fromLTRB(4, 8, 4, 8)),
            AppGroup(dividerIndent: 60, children: [
              _navRow(
                context,
                icon: Icons.palette_outlined,
                title: 'settings.appearance'.tr,
                value: _themeLabel(),
                builder: (ctx) => _buildAppearanceGroup(ctx),
              ),
              AppRow(
                icon: Icons.vibration_rounded,
                title: 'Haptic feedback',
                trailing: Switch(
                  value: controller.hapticsEnabled.value,
                  onChanged: controller.setHapticsEnabled,
                ),
                onTap: () => controller
                    .setHapticsEnabled(!controller.hapticsEnabled.value),
              ),
              // The admin dashboard is a private page (/admin/), not part
              // of the app UI.
              _discordAccountRow(context),
            ]),
            SectionHeader('settings.chat'.tr),
            AppGroup(dividerIndent: 60, children: [
              _navRow(
                context,
                icon: Icons.memory_rounded,
                title: 'Inference mode',
                value: controller.inferenceMode.value == 'local'
                    ? 'Local'
                    : 'Cloud',
                builder: (ctx) => _buildInferenceGroup(ctx),
              ),
            ]),
            if (Get.isRegistered<ClusterService>())
              AppGroup(dividerIndent: 60, children: [
                AppRow(
                  icon: Icons.hub_outlined,
                  title: 'Phone cluster',
                  trailing: Text(
                      switch (Get.find<ClusterService>().role) {
                        ClusterRole.master => 'Master',
                        ClusterRole.worker => 'Worker',
                        ClusterRole.off => 'Off',
                      },
                      style:
                          AppTokens.of(context).caption.copyWith(fontSize: 14)),
                  chevron: true,
                  onTap: () => Get.toNamed(AppRoutes.cluster),
                ),
              ]),
            const SectionHeader('AI servers'),
            AppGroup(dividerIndent: 60, children: [
              _navRow(
                context,
                icon: Icons.key_rounded,
                title: 'AI API key',
                value: controller.hasUserApiKey
                    ? (controller.userApiKeyPrefix.value.isEmpty
                        ? 'Aktif'
                        : controller.userApiKeyPrefix.value)
                    : 'Belum dibuat',
                builder: (ctx) => _buildApiKeyGroup(ctx),
              ),
              _navRow(
                context,
                icon: Icons.insights_rounded,
                title: 'Pemakaian AI',
                value: controller.usageStats.value == null
                    ? 'Lihat chart'
                    : '${controller.usageStats.value!.totals.requests} request',
                builder: (ctx) => _buildUsageGroup(ctx),
              ),
              AppRow(
                icon: Icons.dns_outlined,
                title: 'AI server (Local AI)',
                subtitle: controller.localServerUrl.value.isEmpty
                    ? 'Belum dikonfigurasi'
                    : 'Server lokal · dikonfigurasi otomatis',
                trailing: TextButton(
                  onPressed: controller.syncAiServerFromDashboard,
                  child: const Text('Sync'),
                ),
                onTap: controller.syncAiServerFromDashboard,
              ),
            ]),
            const SectionHeader('About'),
            AppGroup(dividerIndent: 60, children: [
              if (showUpdates) _buildUpdatesRow(context),
              if (showDownloads) _buildDownloadsRow(context),
              _navRow(
                context,
                icon: Icons.smartphone_rounded,
                title: 'Device',
                value: '${device.totalRamGB.value.toStringAsFixed(1)} GB RAM',
                builder: (ctx) => AppGroup(children: [_buildDeviceCard(ctx)]),
                reactive: false,
              ),
              AppRow(
                icon: Icons.article_outlined,
                title: 'Logs',
                chevron: true,
                onTap: () => Get.toNamed(AppRoutes.log),
              ),
              AppRow(
                leading: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF00E5FF)),
                    boxShadow: const [
                      BoxShadow(
                          color: Color(0x5500E5FF), blurRadius: 10),
                    ],
                  ),
                  child: const Icon(Icons.auto_awesome,
                      color: Color(0xFFFF41C8), size: 18),
                ),
                title: 'Portofolio',
                subtitle: 'Arjuna Kelvin Pratama',
                chevron: true,
                onTap: () => Get.toNamed(AppRoutes.portfolio),
              ),
              AppRow(
                leading: const NeonAppIcon(size: 32, radius: 8),
                title: 'AI-Agent PiercingBlow',
                subtitle: controller.appVersion.value.isEmpty
                    ? 'by distro-kelvin'
                    : 'Version ${controller.appVersion.value} · by distro-kelvin',
              ),
            ]),
            // Bagian tersembunyi otomatis kalau admin belum mengisi link.
            Obx(() {
              final config = Get.isRegistered<DashboardConfigService>()
                  ? Get.find<DashboardConfigService>()
                  : null;
              final raw = config?.socialsJson.value ?? '';
              if (raw.isEmpty) return const SizedBox.shrink();
              Map<String, String> socials;
              try {
                final decoded = jsonDecode(raw);
                socials = decoded is Map
                    ? decoded
                        .map((k, v) => MapEntry(k.toString(), v.toString()))
                    : <String, String>{};
              } catch (_) {
                socials = const {};
              }
              if (socials.isEmpty) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SectionHeader('Media sosial',
                      padding: EdgeInsets.fromLTRB(4, 8, 4, 8)),
                  _buildSocialGroup(context, socials),
                ],
              );
            }),
          ],
        );
      }),
    );
  }

  // ─── Media sosial (link diatur dari dashboard admin) ───────────────

  static const _socialDefs = <(String, String, String, Color)>[
    (
      'discord',
      'Discord',
      'assets/icons/social/discord.svg',
      Color(0xFF5865F2)
    ),
    (
      'instagram',
      'Instagram',
      'assets/icons/social/instagram.svg',
      Color(0xFFE1306C)
    ),
    (
      'whatsapp',
      'WhatsApp',
      'assets/icons/social/whatsapp.svg',
      Color(0xFF25D366)
    ),
    (
      'telegram',
      'Telegram',
      'assets/icons/social/telegram.svg',
      Color(0xFF229ED9)
    ),
  ];

  Future<void> _openExternal(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      // Jika browser eksternal tidak bisa dibuka, biarkan diam.
    }
  }

  /// Grup media sosial di About. Link & logo tampil sesuai brand.
  Widget _buildSocialGroup(BuildContext context, Map<String, String> socials) {
    return AppGroup(
      dividerIndent: 60,
      children: [
        for (final (key, label, asset, color) in _socialDefs)
          if ((socials[key] ?? '').trim().isNotEmpty)
            AppRow(
              leading: SvgPicture.asset(
                asset,
                width: 22,
                height: 22,
                colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
              ),
              title: label,
              subtitle: socials[key],
              chevron: true,
              onTap: () => _openExternal(socials[key]!),
            ),
      ],
    );
  }

  /// Row on the main page: icon, title, current value and a chevron that
  /// opens the section on its own page.
  Widget _navRow(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String value,
    required WidgetBuilder builder,
    bool reactive = true,
  }) {
    final t = AppTokens.of(context);
    return AppRow(
      icon: icon,
      title: title,
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 140),
        child: Text(value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.caption.copyWith(fontSize: 14)),
      ),
      chevron: true,
      onTap: () => Get.to(() =>
          _SettingsPage(title: title, builder: builder, reactive: reactive)),
    );
  }

  String _themeLabel() => switch (controller.themeMode.value) {
        ThemeMode.light => 'settings.light'.tr,
        ThemeMode.dark => 'settings.dark'.tr,
        ThemeMode.system => 'settings.system'.tr,
      };

  Widget _buildAppearanceGroup(BuildContext context) {
    final t = AppTokens.of(context);
    return AppGroup(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Theme', style: t.body),
          const SizedBox(height: 10),
          AppSegmented<ThemeMode>(
            items: const [
              (ThemeMode.light, 'Light'),
              (ThemeMode.dark, 'Dark'),
              (ThemeMode.system, 'System'),
            ],
            selected: controller.themeMode.value,
            onChanged: (mode) {
              if (mode != controller.themeMode.value) {
                controller.setThemeMode(mode);
              }
            },
          ),
        ]),
      ),
      _buildFontSizeRow(context),
    ]);
  }

  /// Discord (DS) login/logout row and user account info.
  Widget _discordAccountRow(BuildContext context) {
    final discordService =
        Get.isRegistered<DiscordService>() ? Get.find<DiscordService>() : null;
    if (discordService == null) return const SizedBox.shrink();
    return Obx(() {
      final user = discordService.sessionUser.value;
      final tier = discordService.sessionTier.value;
      final isLoggedIn = user != null;

      String subtitle;
      if (isLoggedIn) {
        subtitle = '@${user.username}'
            '${tier.isNotEmpty ? ' · Tier: ${tier.toUpperCase()}' : ''}'
            ' · Ketuk untuk info akun & ID';
      } else {
        subtitle = discordService.isReady
            ? 'Tamu (10M token) · Login Discord untuk +10M bonus'
            : 'Informasi kuota token & profil user';
      }

      return AppRow(
        icon:
            isLoggedIn ? Icons.discord_rounded : Icons.account_circle_outlined,
        title: 'Informasi akun',
        subtitle: subtitle,
        chevron: true,
        trailing: AppTag(
          isLoggedIn ? 'Terhubung' : 'Detail',
          color: isLoggedIn
              ? const Color(0xFF5865F2)
              : AppTokens.of(context).muted,
        ),
        onTap: () => showAccountInfoSheet(context),
      );
    });
  }

  Widget _buildInferenceGroup(BuildContext context) {
    return AppGroup(dividerIndent: 60, children: [
      if (!kIsWeb)
        AppRow(
          icon: Icons.phone_iphone_rounded,
          title: 'Local (on-device)',
          subtitle: _localSubtitle(),
          selected: controller.inferenceMode.value == 'local',
          onTap: () => controller.setInferenceMode('local'),
        ),
      AppRow(
        icon: Icons.cloud_outlined,
        title: 'Cloud API',
        subtitle: providerLabel(controller),
        selected: controller.inferenceMode.value == 'cloud',
        onTap: () => controller.setInferenceMode('cloud'),
      ),
      if (kIsWeb)
        _tokenQuotaCard(context)
      else
        AppRow(
          icon: Icons.token_outlined,
          title: 'Token balance',
          subtitle: '${controller.tokenBalance.value} tokens remaining '
              '(${controller.tokenUsed.value} used)',
        ),
    ]);
  }

  /// Token quota progress card (web only): used vs. remaining with a progress
  /// bar and the daily reset countdown.
  Widget _tokenQuotaCard(BuildContext context) {
    final t = AppTokens.of(context);
    return Obx(() {
      final used = controller.tokenUsed.value;
      final remaining = controller.tokenRemaining;
      final ratio = controller.tokenUsageRatio;
      // Bar menampilkan SISA kuota: memendek saat terpakai.
      final left = (1 - ratio).clamp(0.0, 1.0);
      // Level: hijau (banyak sisa) → oranye (setengah) → merah (hampir habis).
      final level = left <= 0.2 ? 'critical' : (left <= 0.5 ? 'low' : 'ok');
      final warn = level != 'ok' || remaining <= 0;
      final barColor =
          level == 'critical' ? t.red : (level == 'low' ? t.orange : t.green);
      final tagLabel =
          level == 'critical' ? 'Critical' : (level == 'low' ? 'Low' : 'OK');
      final tagColor =
          level == 'critical' ? t.red : (level == 'low' ? t.orange : t.green);
      return InkWell(
          onTap: () => showAccountInfoSheet(context),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    IconBadge(Icons.token_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Token balance', style: t.bodyStrong),
                          const SizedBox(height: 2),
                          Text(
                            'Local AI server · ${_fmtThousands(controller.maxTokenBalance)} kuota',
                            style: t.caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    AppTag(tagLabel, color: tagColor),
                  ],
                ),
                const SizedBox(height: 12),
                QuotaProgressBar(remaining: left, color: barColor),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${(ratio * 100).round()}% used · ${_fmtThousands(used)} token',
                      style: t.small.copyWith(color: warn ? t.orange : t.muted),
                    ),
                    Text(
                      '${_fmtThousands(remaining)} left',
                      style: t.small.copyWith(
                        fontWeight: FontWeight.w600,
                        color: warn ? t.orange : t.text,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.autorenew_rounded, size: 14, color: t.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        controller.tokenResetLabel,
                        style: t.small.copyWith(color: t.muted),
                      ),
                    ),
                  ],
                ),
                if (remaining <= 0) ...[
                  const SizedBox(height: 10),
                  AppNotice(
                    controller.tokenResetAvailableLabel.isEmpty
                        ? 'Kuota token sudah habis. Jeda reset berjalan — '
                            'kuota baru tersedia setelah '
                            '${controller.effectiveResetDays} hari sejak '
                            'kuota habis.'
                        : 'Kuota token sudah habis. Kuota baru tersedia lagi '
                            '${controller.tokenResetAvailableLabel} '
                            '(jeda ${controller.effectiveResetDays} hari).',
                    icon: Icons.warning_amber_rounded,
                    color: t.red,
                  ),
                ] else if (ratio >= 0.8) ...[
                  const SizedBox(height: 10),
                  AppNotice(
                    'Kuota tinggal ${(ratio * 100).round()}%.',
                    icon: Icons.warning_amber_rounded,
                    color: t.orange,
                  ),
                ],
              ],
            ),
          ));
    });
  }

  /// Angka dengan pemisah ribuan, contoh: 12,000.
  static String _fmtThousands(int v) {
    final s = v.toString();
    final buf = StringBuffer();
    var count = 0;
    for (var i = s.length - 1; i >= 0; i--) {
      if (count > 0 && count % 3 == 0) buf.write(',');
      buf.write(s[i]);
      count++;
    }
    return buf.toString().split('').reversed.join();
  }

  /// Halaman "AI API key": buat key sendiri, salin, tes, dan hapus.
  Widget _buildApiKeyGroup(BuildContext context) {
    final t = AppTokens.of(context);
    final discord = Get.find<DiscordService>();
    final loggedIn = discord.sessionUser.value != null;
    controller.ensureApiKeyStatusLoaded();
    final busy = controller.apiKeyBusy.value;
    final prefix = controller.userApiKeyPrefix.value;
    final fullKey = controller.userApiKey.value;
    final gateway = controller.gatewayBaseUrl;

    if (!loggedIn) {
      return AppGroup(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('API key dibuat per akun', style: t.bodyStrong),
              const SizedBox(height: 6),
              Text(
                'Login dengan Discord dulu supaya key ini terikat ke akun '
                'kamu dan pemakaian token/kredit tercatat.',
                style: t.small,
              ),
              const SizedBox(height: 12),
              AppNotice(
                'Tanpa login, aplikasi memakai kuota token lokal dan tidak '
                'bisa memakai server AI milik admin.',
                icon: Icons.info_outline_rounded,
              ),
            ],
          ),
        ),
      ]);
    }

    return AppGroup(children: [
      Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Base URL gateway', style: t.bodyStrong),
            const SizedBox(height: 8),
            // Base URL ditampilkan saja (salin manual kalau perlu).
            SelectableText(
              gateway,
              style: t.mono.copyWith(fontSize: 13),
              maxLines: 2,
            ),
            const SizedBox(height: 14),
            Text('API key kamu', style: t.bodyStrong),
            const SizedBox(height: 6),
            if (fullKey.isNotEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: SelectableText(
                          fullKey,
                          style: t.mono.copyWith(fontSize: 13),
                          maxLines: 2,
                        ),
                      ),
                      const SizedBox(width: 8),
                      PillButton(
                        label: 'Salin key',
                        icon: Icons.copy_rounded,
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: fullKey));
                          showToast(
                            'API key disalin',
                            'Tempel key ini di aplikasi atau SDK kamu.',
                            tone: ToastTone.success,
                          );
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Key tersimpan terenkripsi di perangkat ini. Key hanya '
                    'ditampilkan sekali saat dibuat.',
                    style: t.small.copyWith(color: t.muted),
                  ),
                ],
              )
            else if (prefix.isNotEmpty)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AppTag(prefix, color: t.accent),
                      const SizedBox(width: 8),
                      Text(
                        'Key aktif di server',
                        style: t.small.copyWith(color: t.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Key tidak tersimpan di perangkat ini. Buat key baru untuk '
                    'menyalinnya lagi (key lama lalu dihapus).',
                    style: t.small.copyWith(color: t.muted),
                  ),
                ],
              )
            else
              Text(
                'Belum ada API key. Buat satu untuk memakai AI server milik '
                'admin lewat gateway.',
                style: t.small.copyWith(color: t.muted),
              ),
            const SizedBox(height: 10),
            Text(
              'API key aktif: ${controller.apiKeyCount.value} dari '
              '${controller.apiKeyLimit.value} (maksimal '
              '${controller.apiKeyLimit.value} per akun).',
              style: t.small.copyWith(color: t.muted),
            ),
            if (controller.apiKeys.isNotEmpty) ...[
              const SizedBox(height: 8),
              // Daftar key: nama, prefix, masa berlaku, dan model yang
              // diizinkan. Tiap baris bisa dihapus sendiri.
              for (final k in controller.apiKeys)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      Icon(Icons.vpn_key_outlined, size: 14, color: t.muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${k.name.isEmpty ? 'API key' : k.name} · ${k.prefix}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.small.copyWith(
                                color: t.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${_formatApiKeyExpiry(k.expiresAt)} · '
                              '${k.allowedModels.isEmpty ? 'semua model' : '${k.allowedModels.length} model'}',
                              style: t.small.copyWith(color: t.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Hapus key ini',
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 18, color: t.muted),
                        onPressed: busy
                            ? null
                            : () async {
                                final error = await controller
                                    .deleteUserApiKey(id: k.id);
                                if (!context.mounted) return;
                                showToast(
                                  error == null ? 'API key dihapus' : 'Gagal',
                                  error ??
                                      'Key ditandai untuk dihapus dalam 3 hari.',
                                  tone: error == null
                                      ? ToastTone.info
                                      : ToastTone.error,
                                );
                              },
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (fullKey.isEmpty)
                  PillButton(
                    label: 'Buat API key',
                    primary: true,
                    icon: Icons.key_rounded,
                    onPressed: busy
                        ? null
                        : () => _createApiKeyWithOptions(context),
                  ),
                PillButton(
                  label: 'Tes koneksi',
                  icon: Icons.wifi_tethering_rounded,
                  onPressed: busy
                      ? null
                      : () async {
                          final result = await controller.testUserApiKey();
                          if (!context.mounted) return;
                          controller.apiKeyTestResult.value = result;
                          showToast(
                            result.startsWith('Berhasil')
                                ? 'Tes berhasil'
                                : 'Tes gagal',
                            result,
                            tone: result.startsWith('Berhasil')
                                ? ToastTone.success
                                : ToastTone.error,
                          );
                        },
                ),
                if (prefix.isNotEmpty)
                  PillButton(
                    label: 'Hapus key',
                    destructive: true,
                    icon: Icons.delete_outline_rounded,
                    onPressed: busy
                        ? null
                        : () async {
                            String currentId = '';
                            for (final k in controller.apiKeys) {
                              if (k.prefix == prefix) {
                                currentId = k.id;
                                break;
                              }
                            }
                            final error = await controller
                                .deleteUserApiKey(id: currentId);
                            if (!context.mounted) return;
                            showToast(
                              error == null ? 'API key dihapus' : 'Gagal',
                              error ??
                                  'Key ditandai untuk dihapus dalam 3 hari.',
                              tone: error == null
                                  ? ToastTone.info
                                  : ToastTone.error,
                            );
                          },
                  ),
              ],
            ),
            if (controller.apiKeyTestResult.value.isNotEmpty) ...[
              const SizedBox(height: 12),
              AppNotice(
                controller.apiKeyTestResult.value,
                icon: Icons.info_outline_rounded,
                color: controller.apiKeyTestResult.value.startsWith('Berhasil')
                    ? t.green
                    : t.orange,
              ),
            ],
            const SizedBox(height: 12),
            AppNotice(
              'Pakai base URL + key di tab Model List untuk memakai AI server '
              'milik admin. Model dengan harga \$0 memakai kuota token, model '
              'berbayar memakai kredit akun.',
              icon: Icons.info_outline_rounded,
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ]);
  }

  /// Dialog pembuatan API key: nama, masa berlaku, dan model yang boleh
  /// dipakai. Hasilnya langsung dikirim ke server lewat controller.
  Future<void> _createApiKeyWithOptions(BuildContext context) async {
    final models = Get.isRegistered<DashboardConfigService>()
        ? Get.find<DashboardConfigService>().models
        : const <AdminModelInfo>[];
    final options = await showDialog<_ApiKeyOptions>(
      context: context,
      builder: (ctx) => _CreateApiKeyDialog(models: models),
    );
    if (options == null || !context.mounted) return;
    final error = await controller.createUserApiKey(
      name: options.name,
      expiresAt: options.expiresAt,
      allowedModels: options.allowedModels,
    );
    if (!context.mounted) return;
    if (error != null) {
      showToast('Gagal', error, tone: ToastTone.error);
    } else {
      showToast(
        'API key dibuat',
        'Salin key ini sekarang — nilai penuhnya tidak ditampilkan lagi.',
        tone: ToastTone.success,
      );
    }
  }

  /// Halaman "Pemakaian AI": chart request/token per hari, model paling
  /// sering dipakai, dan log request terakhir (termasuk error).
  Widget _buildUsageGroup(BuildContext context) {
    final t = AppTokens.of(context);
    final stats = controller.usageStats.value;

    if (stats == null) {
      final loading = controller.usageLoading.value;
      final error = controller.usageError.value;
      return AppGroup(children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (loading) ...[
                Row(children: [
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 10),
                  Text('Memuat pemakaian…', style: t.body),
                ]),
              ] else ...[
                Text(
                  error.isEmpty
                      ? 'Belum ada pemakaian tercatat untuk akun ini.'
                      : error,
                  style: t.small,
                ),
                const SizedBox(height: 12),
                PillButton(
                  label: 'Muat ulang',
                  icon: Icons.refresh_rounded,
                  onPressed: () => controller.loadUsageStats(force: true),
                ),
              ],
            ],
          ),
        ),
      ]);
    }

    final totals = stats.totals;
    final requests = stats.days.map((d) => d.requests).toList();
    final tokens = stats.days.map((d) => d.tokens).toList();
    final errors = stats.days.map((d) => d.errors).toList();
    final maxRequests = requests.fold<int>(0, (a, b) => b > a ? b : a);
    final maxTokens = tokens.fold<int>(0, (a, b) => b > a ? b : a);
    final labels = stats.days.map((d) => _fmtDay(d.date)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Ringkasan total.
        AppGroup(children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: _usageMetric(context, 'Request',
                          _fmtThousands(totals.requests), t.accent)),
                  Expanded(
                      child: _usageMetric(context, 'Token',
                          _fmtThousands(totals.tokens), t.green)),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                      child: _usageMetric(context, 'Kredit',
                          _fmtCredits(totals.credits), t.orange)),
                  Expanded(
                      child: _usageMetric(
                          context,
                          'Error',
                          _fmtThousands(totals.errors),
                          totals.errors > 0 ? t.red : t.muted)),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  Text(
                    'Prompt ${_fmtThousands(totals.promptTokens)} · '
                    'Output ${_fmtThousands(totals.completionTokens)} token',
                    style: t.small.copyWith(color: t.muted),
                  ),
                  const Spacer(),
                  PillButton(
                    label: 'Muat ulang',
                    icon: Icons.refresh_rounded,
                    onPressed: controller.usageLoading.value
                        ? null
                        : () => controller.loadUsageStats(force: true),
                  ),
                ]),
              ],
            ),
          ),
        ]),
        const SectionHeader('14 hari terakhir',
            padding: EdgeInsets.fromLTRB(4, 8, 4, 8)),
        AppGroup(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Text('Request per hari', style: t.bodyStrong),
                  const Spacer(),
                  Text('maks ${_fmtThousands(maxRequests)}',
                      style: t.small.copyWith(color: t.muted)),
                ]),
                const SizedBox(height: 10),
                _UsageBars(
                  values: requests,
                  labels: labels,
                  maxValue: maxRequests,
                  color: t.accent,
                  legend: 'request',
                ),
                const SizedBox(height: 18),
                Row(children: [
                  Text('Token per hari', style: t.bodyStrong),
                  const Spacer(),
                  Text('maks ${_fmtThousands(maxTokens)}',
                      style: t.small.copyWith(color: t.muted)),
                ]),
                const SizedBox(height: 10),
                _UsageBars(
                  values: tokens,
                  labels: labels,
                  maxValue: maxTokens,
                  color: t.green,
                  legend: 'token',
                ),
                if (errors.any((e) => e > 0)) ...[
                  const SizedBox(height: 14),
                  Text(
                    'Hari dengan error: '
                    '${[
                      for (var i = 0; i < errors.length; i++)
                        if (errors[i] > 0) '${labels[i]} (${errors[i]})',
                    ].join(', ')}',
                    style: t.small.copyWith(color: t.orange),
                  ),
                ],
              ],
            ),
          ),
        ]),
        const SectionHeader('Model paling dipakai',
            padding: EdgeInsets.fromLTRB(4, 8, 4, 8)),
        _usageScrollGroup(
          context,
          stats.models.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Belum ada model yang dipakai.',
                        style: t.small.copyWith(color: t.muted)),
                  )
                ]
              : [
                  for (final model in stats.models)
                    AppRow(
                      icon: Icons.smart_toy_outlined,
                      title: model.name,
                      subtitle:
                          '${_fmtThousands(model.requests)} request · '
                          '${_fmtThousands(model.tokens)} token · '
                          '${_fmtCredits(model.credits)} kredit'
                          '${model.errors > 0 ? ' · ${model.errors} error' : ''}',
                      trailing: model.errors > 0
                          ? AppTag('${model.errors} err', color: t.red)
                          : null,
                    ),
                ],
          maxHeight: 260,
        ),
        const SectionHeader('Log terakhir',
            padding: EdgeInsets.fromLTRB(4, 8, 4, 8)),
        _usageScrollGroup(
          context,
          stats.events.isEmpty
              ? [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text('Belum ada request tercatat.',
                        style: t.small.copyWith(color: t.muted)),
                  )
                ]
              : [
                  for (final event
                      in stats.events.where(_isVisibleUserLog).take(30))
                    AppRow(
                      icon: event.ok
                          ? Icons.check_circle_outline_rounded
                          : Icons.error_outline_rounded,
                      title: event.modelName,
                      subtitle: [
                        _fmtTime(event.time),
                        // RPM aktif → tampilkan nilai RPM-nya; RPM dimatikan
                        // per model di dashboard → tampilkan potongan token
                        // atau kredit (mengikuti settingan dashboard).
                        if (event.rpmLimit > 0)
                          'RPM kuota ${event.rpmUsed}/${event.rpmLimit}',
                        if (event.tokens > 0)
                          '${_fmtThousands(event.promptTokens)}+'
                              '${_fmtThousands(event.completionTokens)} token',
                        if (event.credits > 0)
                          '${_fmtCredits(event.credits)} kredit',
                        if (event.rpmLimit == 0 &&
                            event.tokens == 0 &&
                            event.credits == 0 &&
                            event.ok)
                          event.mode == 'credit'
                              ? 'Kredit'
                              : event.mode == 'rpm'
                                  ? 'RPM kuota'
                                  : 'Token',
                        if (!event.ok)
                          'status ${event.status}${event.error.isEmpty ? '' : ' · ${event.error}'}',
                      ].join(' · '),
                    ),
                ],
          maxHeight: 330,
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Log disimpan maksimal 60 request terakhir dan 30 hari terakhir. '
            'RPM x/y = RPM terpakai dari jatah model (beban RPM); kalau RPM '
            'dimatikan per model di dashboard admin, yang terpotong adalah '
            'token / kredit sesuai settingan dashboard. '
            'Pemakaian dihitung dari gateway (semua perangkat).',
            style: t.small.copyWith(color: t.muted),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  /// Grup daftar dengan tinggi maksimum — konten di-scroll di dalam kartu
  /// supaya halaman tidak memanjang ke bawah (Model paling dipakai / Log).
  Widget _usageScrollGroup(BuildContext context, List<Widget> items,
      {double maxHeight = 300}) {
    final t = AppTokens.of(context);
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i++) {
      if (i > 0) {
        rows.add(Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Container(height: 0.5, color: t.hairline),
        ));
      }
      rows.add(items[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.hairline, width: 0.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: SingleChildScrollView(
          primary: false,
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: rows,
          ),
        ),
      ),
    );
  }

  Widget _usageMetric(
      BuildContext context, String label, String value, Color color) {
    final t = AppTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.small.copyWith(color: t.muted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: t.bodyStrong.copyWith(
            fontSize: 20,
            color: color,
            fontFeatures: _tabular,
          ),
        ),
      ],
    );
  }

  static String _fmtDay(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}';

  static String _fmtTime(DateTime time) =>
      '${_fmtDay(time)} ${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  static String _fmtCredits(double value) {
    if (value == 0) return '0';
    if (value.abs() < 0.0001) return value.toStringAsExponential(2);
    final text = value.toStringAsFixed(4);
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }

  Widget _buildUpdatesRow(BuildContext context) {
    final updates = Get.find<UpdateService>();
    final t = AppTokens.of(context);
    final update = updates.availableUpdate.value;
    final downloading = updates.state.value == UpdateState.downloading;
    return AppRow(
      icon: Icons.system_update_rounded,
      title: 'App updates',
      trailing: update != null
          ? AppTag(
              downloading
                  ? '${(updates.progress.value * 100).round()}%'
                  : '${update.version} available',
              color: t.accent)
          : Text('Up to date', style: t.caption.copyWith(fontSize: 14)),
      chevron: true,
      onTap: () => Get.to(() => _SettingsPage(
          title: 'App updates', builder: (ctx) => _buildUpdatesGroup(ctx))),
    );
  }

  // ─── Download aplikasi (hanya web) — link di-set di dashboard admin ───

  Widget _buildDownloadsRow(BuildContext context) {
    if (!Get.isRegistered<UpdateService>()) return const SizedBox.shrink();
    final updates = Get.find<UpdateService>();
    return Obx(() {
      final version = updates.adminReleaseVersion.value;
      return AppRow(
        icon: Icons.download_rounded,
        title: 'Download aplikasi',
        subtitle: version.isNotEmpty
            ? 'Versi terbaru: $version'
            : 'Windows · Android · iOS',
        chevron: true,
        onTap: () => Get.to(() => _SettingsPage(
            title: 'Download aplikasi',
            builder: (ctx) => _buildDownloadsGroup(ctx))),
      );
    });
  }

  Widget _buildDownloadsGroup(BuildContext context) {
    if (!Get.isRegistered<UpdateService>()) {
      return AppGroup(dividerIndent: 60, children: const [
        Padding(
          padding: EdgeInsets.all(16),
          child: Text('Layanan unduhan tidak tersedia.'),
        ),
      ]);
    }
    final updates = Get.find<UpdateService>();
    final t = AppTokens.of(context);
    Future<void> open(String url) async {
      if (url.isEmpty) return;
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    }

    return Obx(() {
      final version = updates.adminReleaseVersion.value;
      final windows = updates.releaseWindowsUrl.value;
      final android = updates.releaseAndroidUrl.value;
      final ios = updates.releaseIosUrl.value;

      Widget platform(String iconKey, String label, String sub, String url) {
        final enabled = url.isNotEmpty;
        return AppRow(
          icon: iconKey == 'android'
              ? Icons.android_rounded
              : iconKey == 'ios'
                  ? Icons.phone_iphone_rounded
                  : Icons.desktop_windows_rounded,
          title: label,
          subtitle: enabled ? sub : 'Link belum di-set di dashboard admin',
          trailing: enabled
              ? Icon(Icons.arrow_forward_rounded, color: t.muted, size: 20)
              : Text('Segera', style: t.caption.copyWith(fontSize: 12)),
          chevron: enabled,
          onTap: enabled ? () => open(url) : null,
        );
      }

      return AppGroup(dividerIndent: 60, children: [
        if (version.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text('Versi terbaru: $version', style: t.bodyStrong),
          ),
        platform('windows', 'Windows Desktop', 'File .zip portable', windows),
        platform('android', 'Android', 'Install file APK', android),
        platform('ios', 'iOS', 'TestFlight', ios),
      ]);
    });
  }

  Widget _buildUpdatesGroup(BuildContext context) {
    final updates = Get.find<UpdateService>();
    final update = updates.availableUpdate.value;
    final checking = updates.state.value == UpdateState.checking;
    final checked = updates.lastCheck.value;
    final current = updates.currentVersion.value;
    final String status;
    if (update != null) {
      status = 'You have $current · see what\'s new';
    } else if (checked != null) {
      status = 'Up to date · checked ${_ago(checked)}';
    } else {
      status = 'Not checked yet';
    }
    return AppGroup(dividerIndent: 60, children: [
      AppRow(
        icon: update != null ? Icons.download_rounded : Icons.refresh_rounded,
        title: update != null
            ? 'Update to ${update.version}'
            : 'Check for updates',
        subtitle: status,
        trailing: checking
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2))
            : null,
        chevron: !checking,
        onTap: checking
            ? null
            : () async {
                if (update != null) {
                  updates.showUpdateSheet(context);
                  return;
                }
                final found = await updates.checkForUpdate(manual: true);
                if (found != null && context.mounted) {
                  updates.showUpdateSheet(context);
                }
              },
      ),
      AppRow(
        icon: Icons.schedule_rounded,
        title: 'Check automatically',
        subtitle: 'Look for a new release once a day',
        trailing: Switch(
          value: updates.autoCheck.value,
          onChanged: updates.setAutoCheck,
        ),
        onTap: () => updates.setAutoCheck(!updates.autoCheck.value),
      ),
    ]);
  }

  static String _ago(DateTime time) {
    final d = DateTime.now().difference(time);
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes}m ago';
    if (d.inDays < 1) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

  // ── Building blocks ─────────────────────────────────────────────────────

  /// Consistent slider row: label left, value right, slider below, then an
  /// optional caption and trailing widget (e.g. a warning notice).
  Widget _sliderRow(
    BuildContext context, {
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    int? divisions,
    required ValueChanged<double> onChanged,
    Color? color,
    String? caption,
    List<Widget> below = const [],
  }) {
    final t = AppTokens.of(context);
    final c = color ?? t.accent;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: Text(label, style: t.body)),
            const SizedBox(width: 12),
            Text(valueLabel,
                style: t.body.copyWith(
                    color: color ?? t.muted,
                    fontWeight: color != null ? FontWeight.w600 : null,
                    fontFeatures: _tabular)),
          ]),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: c,
            inactiveTrackColor: t.fill,
            thumbColor: Colors.white,
            overlayColor: c.withValues(alpha: 0.12),
            trackShape: const RoundedRectSliderTrackShape(),
            thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 10, elevation: 2),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            tickMarkShape: SliderTickMarkShape.noTickMark,
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        if (caption != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(caption, style: t.small),
          ),
        for (final w in below)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: w,
          ),
      ]),
    );
  }

  // ── Sections ────────────────────────────────────────────────────────────

  String _localSubtitle() {
    final inf = Get.find<InferenceService>();
    final localImage = Get.find<LocalImageService>();
    if (inf.isModelLoaded.value) {
      return 'Active: ${inf.loadedModelName.value}';
    } else if (localImage.isModelLoaded.value) {
      return 'Active: ${localImage.loadedModelName.value}';
    }
    return 'No model loaded';
  }

  Widget _buildFontSizeRow(BuildContext context) {
    final t = AppTokens.of(context);
    const min = 0.8;
    const max = 1.4;
    final v = controller.fontScale.value;

    String scaleLabel(double v) {
      if (v <= 0.85) return 'XS';
      if (v <= 0.95) return 'Small';
      if (v <= 1.05) return 'Recommended';
      if (v <= 1.15) return 'Large';
      if (v <= 1.25) return 'XL';
      return 'XXL';
    }

    final isDefault = v >= 0.9 && v <= 0.95;
    Widget marker(String s, {bool on = false}) => Text(s,
        style: t.small.copyWith(
            fontSize: 11,
            color: on ? t.text : t.faint,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400));

    return _sliderRow(
      context,
      label: 'Text size',
      valueLabel: scaleLabel(v),
      value: v,
      min: min,
      max: max,
      divisions: 12,
      onChanged: (v) => controller.setFontScale(v),
      below: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          marker('XS'),
          marker('Small (default)', on: isDefault),
          marker('Large'),
        ]),
      ],
    );
  }

  Widget _buildDeviceCard(BuildContext context) {
    return Obx(() {
      final t = AppTokens.of(context);
      final device = Get.find<DeviceInfoService>();
      final ram = device.totalRamGB.value.toStringAsFixed(1);
      final (String tierName, String tierHint) =
          switch (device.deviceTier.value) {
        'low' => ('Low RAM', 'Use small models only'),
        'mid' => ('Mid-range', 'Good for 1–3B models'),
        'high' => ('High-end', 'Can run 3–7B models'),
        'ultra' => ('Ultra', 'Full performance mode'),
        _ => ('', ''),
      };
      final isLow = device.deviceTier.value == 'low';

      final soc = device.socFamily.value;
      final quantWarning = soc.quantWarning;

      // Identitas ringkas: judul kartu mengikuti platform yang dipakai.
      final browserLabel = device.browserLabel;
      final title = kIsWeb
          ? (browserLabel.isNotEmpty ? browserLabel : 'Browser web')
          : (device.platformLabel.value.isNotEmpty
              ? device.platformLabel.value
              : '$ram GB RAM');
      final subtitleParts = <String>[
        if (kIsWeb) ...[
          if (device.platformLabel.value.isNotEmpty)
            device.platformLabel.value,
        ] else ...[
          '$ram GB RAM',
          if (device.architecture.value.isNotEmpty) device.architecture.value,
        ],
        if (device.deviceModel.value.isNotEmpty) device.deviceModel.value,
      ];
      final subtitle = subtitleParts.join(' · ');

      final screen = device.screenResolution.value.isNotEmpty
          ? device.screenResolution.value
          : () {
              final size = MediaQuery.sizeOf(context);
              final dpr = MediaQuery.devicePixelRatioOf(context);
              return '${(size.width * dpr).round()} × '
                  '${(size.height * dpr).round()}';
            }();
      final isWindows = !kIsWeb &&
          device.osName.value.toLowerCase().contains('windows');
      final isPhone = !kIsWeb && !device.isDesktop.value;
      final icon = kIsWeb
          ? Icons.public_rounded
          : (isPhone ? Icons.smartphone_rounded : Icons.computer_rounded);

      Widget kv(String k, String v, {Color? color, Widget? trailing}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              Text(k, style: t.caption.copyWith(fontSize: 14)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(v,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                        fontSize: 14,
                        color: color ?? t.text,
                        fontFeatures: _tabular)),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 6),
                trailing,
              ],
            ]),
          );

      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconBadge(icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodyStrong.copyWith(fontFeatures: _tabular)),
                    if (subtitle.isNotEmpty || tierHint.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                          subtitle.isNotEmpty
                              ? subtitle
                              : (tierHint.isNotEmpty ? tierHint : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.caption),
                    ],
                  ]),
            ),
            if (tierName.isNotEmpty) ...[
              const SizedBox(width: 10),
              AppTag(tierName, color: isLow ? t.orange : null),
            ],
          ]),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Container(height: 0.5, color: t.hairline),
          ),
          // ── Identitas platform ─────────────────────────────────────────
          if (device.osName.value.isNotEmpty)
            kv(kIsWeb ? 'Sistem operasi' : 'Sistem',
                device.platformLabel.value.isNotEmpty
                    ? device.platformLabel.value
                    : device.osName.value),
          if (!kIsWeb && device.osVersion.value.isNotEmpty)
            kv('Versi', device.osVersion.value),
          if (kIsWeb && browserLabel.isNotEmpty) kv('Browser', browserLabel),
          if (device.deviceModel.value.isNotEmpty)
            kv('Model perangkat', device.deviceModel.value),
          if (device.cpuModel.value.isNotEmpty) kv('CPU', device.cpuModel.value),
          if (device.gpuModel.value.isNotEmpty) kv('GPU', device.gpuModel.value),
          if (device.architecture.value.isNotEmpty && !isWindows)
            kv('Arsitektur', device.architecture.value),
          if (device.hostName.value.isNotEmpty)
            kv('Hostname', device.hostName.value),
          kv('Resolusi layar', screen),
          if (kIsWeb)
            kv(
              'IP address',
              device.ipAddress.value.isNotEmpty
                  ? device.ipAddress.value
                  : (device.isLoadingIp.value ? 'Memuat…' : 'Tidak tersedia'),
              trailing: device.isLoadingIp.value
                  ? const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    )
                  : IconButton(
                      tooltip: 'Muat ulang IP',
                      icon: Icon(Icons.refresh_rounded,
                          size: 15, color: t.muted),
                      onPressed: device.refreshIp,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 24, minHeight: 24),
                    ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Container(height: 0.5, color: t.hairline),
          ),
          // ── Memori & batas inferensi ───────────────────────────────────
          kv('RAM total', '$ram GB',
              color: isLow ? t.orange : null),
          kv('Available memory',
              '${device.availableRamGB.value.toStringAsFixed(1)} GB'),
          if (soc != platform_info.SocFamily.unknown) ...[
            kv('Chipset', soc.displayName),
            kv('Recommended quant', soc.recommendedQuant,
                color: quantWarning != null ? t.orange : null),
          ],
          if (quantWarning != null) ...[
            const SizedBox(height: 10),
            AppNotice(quantWarning,
                icon: Icons.warning_amber_rounded, color: t.orange),
          ],
        ]),
      );
    });
  }
}

/// A settings section on its own page. Rebuilds with the controller state.
class _SettingsPage extends StatelessWidget {
  final String title;
  final WidgetBuilder builder;

  /// Rebuild on controller changes. Off for pages that read no observables
  /// (or manage their own Obx), which GetX would otherwise reject.
  final bool reactive;
  const _SettingsPage(
      {required this.title, required this.builder, this.reactive = true});

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      appBar: appScreenBar(context, title: title, showBack: true),
      body: reactive ? Obx(() => _list(context)) : _list(context),
    );
  }

  Widget _list(BuildContext context) => ListView(
    primary: false,
        padding: kPagePadding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [const SizedBox(height: 8), builder(context)],
      );
}

/// Grafik batang sederhana untuk pemakaian harian (request/token).
///
/// Sengaja tanpa paket chart tambahan supaya ringan dan tetap konsisten
/// dengan tema aplikasi (warna dari [AppTokens]).
class _UsageBars extends StatelessWidget {
  const _UsageBars({
    required this.values,
    required this.labels,
    required this.maxValue,
    required this.color,
    required this.legend,
  });

  final List<int> values;
  final List<String> labels;
  final int maxValue;
  final Color color;
  final String legend;

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    if (values.isEmpty) {
      return Container(
        height: 70,
        decoration: BoxDecoration(
          color: t.fill,
          borderRadius: BorderRadius.circular(6),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 70,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < values.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Tooltip(
                      message: '${labels[i]} · ${values[i]} $legend',
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: _factor(values[i]),
                          child: Container(
                            decoration: BoxDecoration(
                              color: values[i] == 0 ? t.hairline : color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(children: [
          Text(labels.first, style: t.small.copyWith(color: t.muted)),
          const Spacer(),
          Text(labels[labels.length ~/ 2],
              style: t.small.copyWith(color: t.muted)),
          const Spacer(),
          Text(labels.last, style: t.small.copyWith(color: t.muted)),
        ]),
      ],
    );
  }

  /// Batang hari kosong tetap terlihat tipis supaya grafik tidak "hilang".
  double _factor(int value) {
    if (value <= 0 || maxValue <= 0) return 0.04;
    return (0.08 + (value / maxValue) * 0.92).clamp(0.04, 1.0);
  }
}

/// Label masa berlaku API key: "Never" atau tanggal kedaluwarsa.
String _formatApiKeyExpiry(int expiresAt) {
  if (expiresAt <= 0) return 'Never expires';
  final d = DateTime.fromMillisecondsSinceEpoch(expiresAt);
  final expired = DateTime.now().millisecondsSinceEpoch >= expiresAt;
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${expired ? 'Expired' : 'Expires'} '
      '${d.day} ${months[d.month - 1]} ${d.year}';
}

/// Opsi yang dipilih di dialog pembuatan API key.
class _ApiKeyOptions {
  const _ApiKeyOptions({
    required this.name,
    required this.expiresAt,
    required this.allowedModels,
  });

  final String name;
  final int expiresAt;
  final List<String> allowedModels;
}

/// Form pembuatan API key di Settings: nama, masa berlaku (never/custom),
/// dan model yang diizinkan.
class _CreateApiKeyDialog extends StatefulWidget {
  const _CreateApiKeyDialog({required this.models});

  final List<AdminModelInfo> models;

  @override
  State<_CreateApiKeyDialog> createState() => _CreateApiKeyDialogState();
}

class _CreateApiKeyDialogState extends State<_CreateApiKeyDialog> {
  final _name = TextEditingController();
  final _selected = <String>{};
  String _expiry = 'never';
  DateTime? _customDate;
  String _error = '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  int get _expiresAt {
    final now = DateTime.now();
    switch (_expiry) {
      case '7':
        return now.add(const Duration(days: 7)).millisecondsSinceEpoch;
      case '30':
        return now.add(const Duration(days: 30)).millisecondsSinceEpoch;
      case '90':
        return now.add(const Duration(days: 90)).millisecondsSinceEpoch;
      case 'custom':
        final d = _customDate;
        if (d == null) return 0;
        return DateTime(d.year, d.month, d.day, 23, 59, 59)
            .millisecondsSinceEpoch;
      default:
        return 0;
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _customDate ?? now.add(const Duration(days: 30)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 3650)),
    );
    if (picked != null) setState(() => _customDate = picked);
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Nama key wajib diisi.');
      return;
    }
    if (_expiry == 'custom' && _customDate == null) {
      setState(() => _error = 'Pilih tanggal kedaluwarsa dulu.');
      return;
    }
    final models = _selected.toList()..sort();
    Navigator.pop(
      context,
      _ApiKeyOptions(name: name, expiresAt: _expiresAt, allowedModels: models),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppTokens.of(context);
    return AlertDialog(
      backgroundColor: t.surface,
      title: Text('Buat API key', style: t.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nama key', style: t.label),
            const SizedBox(height: 6),
            TextField(
              controller: _name,
              style: t.body,
              decoration: const InputDecoration(
                hintText: 'mis. CLI laptop',
                isDense: true,
              ),
            ),
            const SizedBox(height: 14),
            Text('Masa berlaku', style: t.label),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final opt in const [
                  ('never', 'Never'),
                  ('7', '7 hari'),
                  ('30', '30 hari'),
                  ('90', '90 hari'),
                  ('custom', 'Custom'),
                ])
                  ChoiceChip(
                    label: Text(opt.$2, style: t.small),
                    selected: _expiry == opt.$1,
                    onSelected: (_) => setState(() => _expiry = opt.$1),
                  ),
              ],
            ),
            if (_expiry == 'custom') ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _customDate == null
                          ? 'Belum ada tanggal dipilih'
                          : _formatApiKeyExpiry(
                              DateTime(_customDate!.year, _customDate!.month,
                                      _customDate!.day, 23, 59, 59)
                                  .millisecondsSinceEpoch),
                      style: t.small.copyWith(color: t.muted),
                    ),
                  ),
                  TextButton(
                    onPressed: _pickDate,
                    child: const Text('Pilih tanggal'),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: Text('Model yang diizinkan', style: t.label)),
                TextButton(
                  onPressed: () => setState(() {
                    if (widget.models.isNotEmpty &&
                        _selected.length == widget.models.length) {
                      _selected.clear();
                    } else {
                      _selected
                        ..clear()
                        ..addAll(widget.models.map((m) => m.modelId));
                    }
                  }),
                  child: Text(
                    widget.models.isNotEmpty &&
                            _selected.length == widget.models.length
                        ? 'Kosongkan'
                        : 'Pilih semua',
                    style: t.small,
                  ),
                ),
              ],
            ),
            Text(
              _selected.isEmpty
                  ? 'Semua model diizinkan.'
                  : '${_selected.length} model dipilih.',
              style: t.small.copyWith(color: t.muted),
            ),
            if (widget.models.isNotEmpty) ...[
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(maxHeight: 180),
                decoration: BoxDecoration(
                  border: Border.all(color: t.hairline),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final m in widget.models)
                      CheckboxListTile(
                        dense: true,
                        value: _selected.contains(m.modelId),
                        title: Text(m.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.small),
                        subtitle: Text(m.modelId,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.small.copyWith(color: t.muted)),
                        onChanged: (v) => setState(() {
                          if (v == true) {
                            _selected.add(m.modelId);
                          } else {
                            _selected.remove(m.modelId);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ],
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_error, style: t.small.copyWith(color: t.red)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.key_rounded, size: 16),
          label: const Text('Buat key'),
        ),
      ],
    );
  }
}
