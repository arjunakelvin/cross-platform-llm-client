import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controllers/cloud_model_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/ui.dart' show showToast, ToastTone;
import '../../core/web_style.dart';
import '../../services/ai_vendors.dart';
import '../../services/dashboard_config_service.dart';
import '../../services/discord_service.dart';
import '../../views/web/web_nav_intent.dart';
import '../model_view.dart' show ModelView;
import '../../widgets/vendor_logo.dart';
import '../../widgets/web/web_ui.dart';

/// Vendor-first model catalog. Locked PRO/VIP models stay visible with an
/// explicit upgrade CTA; access state comes from the signed-in account.
class WebModelsView extends StatefulWidget {
  const WebModelsView({super.key});

  @override
  State<WebModelsView> createState() => _WebModelsViewState();
}

class _WebModelsViewState extends State<WebModelsView> {
  final TextEditingController _search = TextEditingController();
  String _vendor = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Get.isRegistered<DashboardConfigService>()) {
        Get.find<DashboardConfigService>().ensureLoaded();
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String get _userTier {
    if (!Get.isRegistered<DiscordService>()) return 'free';
    final ds = Get.find<DiscordService>();
    final raw = ds.sessionTier.value.isNotEmpty
        ? ds.sessionTier.value
        : (ds.sessionAccount.value?.tier ?? 'free');
    final v = raw.trim().toLowerCase();
    return v.isEmpty ? 'free' : v;
  }

  @override
  Widget build(BuildContext context) {
    final config = Get.find<DashboardConfigService>();
    return Obx(() {
      final models = config.models;
      final query = _search.text.trim().toLowerCase();
      final vendorIds = <String>{for (final m in models) m.vendor};
      final vendors = <AiVendor>[
        for (final v in aiVendorList)
          if (vendorIds.contains(v.id)) v,
        for (final id in vendorIds)
          if (!aiVendorList.any((v) => v.id == id)) vendorFor(id),
      ];
      final filtered = models.where((m) {
        if (_vendor != 'all' && m.vendor != _vendor) return false;
        if (query.isEmpty) return true;
        return '${m.displayName} ${m.modelId} ${vendorFor(m.vendor).label}'
            .toLowerCase()
            .contains(query);
      }).toList()
        ..sort((a, b) {
          final byVendor = vendorFor(a.vendor).label.compareTo(vendorFor(b.vendor).label);
          if (byVendor != 0) return byVendor;
          return a.displayName.compareTo(b.displayName);
        });

      return WebPage(
        eyebrow: 'Catalog',
        title: 'Models',
        subtitle:
            'Browse every model by vendor. Access tier is shown on each model.',
        actions: [
          WebIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh catalog',
            onPressed: config.isLoading.value ? null : () => config.refresh(),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(builder: (context, constraints) {
              final search = WebField(
                controller: _search,
                hint: 'Search models, vendors or IDs…',
                onChanged: (_) => setState(() {}),
                onClear: () {
                  _search.clear();
                  setState(() {});
                },
              );
              if (constraints.maxWidth < 640) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    search,
                    const SizedBox(height: WebSpace.md),
                    _countLabel(config, filtered.length),
                  ],
                );
              }
              return Row(
                children: [
                  SizedBox(width: 340, child: search),
                  const SizedBox(width: WebSpace.lg),
                  Expanded(child: _countLabel(config, filtered.length)),
                ],
              );
            }),
            const SizedBox(height: WebSpace.lg),
            Wrap(
              spacing: WebSpace.sm,
              runSpacing: WebSpace.sm,
              children: [
                WebFilterChip(
                  label: 'All vendors',
                  selected: _vendor == 'all',
                  count: models.length,
                  onTap: () => setState(() => _vendor = 'all'),
                ),
                for (final v in vendors)
                  WebFilterChip(
                    label: v.label,
                    selected: _vendor == v.id,
                    count: models.where((m) => m.vendor == v.id).length,
                    onTap: () => setState(() => _vendor = v.id),
                  ),
              ],
            ),
            const SizedBox(height: WebSpace.xxl),
            if (config.isLoading.value && models.isEmpty)
              _ModelsSkeleton()
            else if (models.isEmpty)
              WebEmpty(
                icon: Icons.dns_outlined,
                title: 'No models configured',
                message:
                    'The admin has not published any AI server model yet. '
                    'Models added in the dashboard appear here automatically.',
                action: WebButton(
                  label: 'Refresh',
                  icon: Icons.refresh_rounded,
                  kind: WebButtonKind.secondary,
                  onPressed: () => config.refresh(),
                ),
              )
            else if (filtered.isEmpty)
              WebEmpty(
                icon: Icons.search_off_rounded,
                title: 'No models match this filter',
                message: 'Try another vendor or a different search term.',
                action: WebButton(
                  label: 'Reset filters',
                  kind: WebButtonKind.secondary,
                  onPressed: () {
                    _search.clear();
                    setState(() => _vendor = 'all');
                  },
                ),
              )
            else
              LayoutBuilder(builder: (context, constraints) {
                final w = constraints.maxWidth;
                final cols = w >= 1120 ? 3 : (w >= 760 ? 2 : 1);
                const gap = WebSpace.lg;
                final width = (w - gap * (cols - 1)) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final model in filtered)
                      SizedBox(
                        width: width,
                        child: _ModelCard(
                          model: model,
                          userTier: _userTier,
                          onOpen: () => _showDetails(context, model),
                          onUse: () => _useModel(context, model),
                          onUpgrade: () =>
                              WebNavIntent.openPricing(tier: _requiredTier(model)),
                        ),
                      ),
                  ],
                );
              }),
          ],
        ),
      );
    });
  }

  Widget _countLabel(DashboardConfigService config, int visible) {
    final t = WebTokens.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            '${config.models.length} models across '
            '${config.models.map((m) => m.vendor).toSet().length} vendors'
            '${visible == config.models.length ? '' : ' · $visible shown'}',
            style: t.small,
          ),
        ),
        if (config.isLoading.value)
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
      ],
    );
  }

  Future<void> _useModel(BuildContext context, AdminModelInfo model) async {
    if (!model.allowsTier(_userTier) || !model.isAvailable) return;
    final settings = Get.find<SettingsController>();
    final cloud = Get.find<CloudModelController>();
    if (model.serverBaseUrl.isNotEmpty) {
      await settings.setLocalServerUrl(
        DashboardConfigService.normalizeAiBase(model.serverBaseUrl),
      );
    }
    await cloud.selectModel('local', model.modelId);
    if (!context.mounted) return;
    showToast('Model active', model.displayName, tone: ToastTone.success);
  }

  Future<void> _showDetails(
      BuildContext context, AdminModelInfo model) async {
    final config = Get.find<DashboardConfigService>();
    final t = WebTokens.of(context);
    final stat = config.modelStats[model.modelId];
    final required = _requiredTier(model);
    final allowed = model.allowsTier(_userTier);
    await showWebModal<void>(
      context: context,
      title: model.displayName,
      subtitle: '${vendorFor(model.vendor).label} · ${model.serverName}',
      maxWidth: 720,
      builder: (ctx) {
        final ct = WebTokens.of(ctx);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                WebBadge(
                  label: _tierLabel(required),
                  color: _tierColor(ct, required),
                  dense: true,
                  icon: required == 'free' ? null : Icons.lock_outline_rounded,
                ),
                WebBadge(
                  label: model.usesCredits ? 'Credit' : 'Tokens',
                  color: ct.accent,
                ),
                WebBadge(
                  label: model.healthLabel,
                  color: model.healthColor,
                  dense: true,
                  icon: Icons.circle,
                ),
                if (model.rpmEnabled)
                  WebBadge(label: 'RPM limited', color: ct.textMuted, dense: true),
                if (model.eventEndDate != null)
                  WebBadge(
                      label: 'Event ends ${_dateLabel(model.eventEndDate!)}',
                      color: ct.amber,
                      dense: true,
                      icon: Icons.event_outlined),
              ],
            ),
            const SizedBox(height: WebSpace.xl),
            Text('Specifications', style: ct.h2.copyWith(fontSize: 15)),
            const SizedBox(height: WebSpace.sm),
            WebKeyValue(label: 'Vendor', value: vendorFor(model.vendor).label),
            WebKeyValue(label: 'Server', value: model.serverName),
            if (model.runtime.isNotEmpty)
              WebKeyValue(label: 'Runtime', value: model.runtime),
            WebKeyValue(
                label: 'Context',
                value: model.contextSize > 0
                    ? '${_compactNumber(model.contextSize)} tokens'
                    : '—'),
            if (model.maxOutput > 0)
              WebKeyValue(
                  label: 'Max output',
                  value: '${_compactNumber(model.maxOutput)} tokens'),
            WebKeyValue(label: 'Input price', value: model.inputPriceLabel),
            WebKeyValue(label: 'Output price', value: model.outputPriceLabel),
            WebKeyValue(
                label: 'Billing', value: model.usesCredits ? 'Credit' : 'Token quota'),
            WebKeyValue(label: 'Access tier', value: _tierLabel(required)),
            WebKeyValue(
                label: 'RPM',
                value: model.rpmEnabled ? 'Limited by account tier' : 'Free'),
            if (model.addedAt != null)
              WebKeyValue(label: 'Added', value: _dateLabel(model.addedAt!)),
            if (model.capabilities.isNotEmpty) ...[
              const SizedBox(height: WebSpace.md),
              Text('Capabilities', style: ct.label),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cap in model.capabilities)
                    WebBadge(
                      label: ModelView.capabilityLabel(cap),
                      color: ct.accent,
                      dense: true,
                      icon: ModelView.capabilityIcon(cap),
                    ),
                ],
              ),
            ],
            const SizedBox(height: WebSpace.xxl),
            Text('24-hour timeline', style: ct.h2.copyWith(fontSize: 15)),
            const SizedBox(height: 4),
            Text(
              'Prompt cache hit rate per hour. Bars turn amber when the hit '
              'rate drops below 50%.',
              style: ct.small,
            ),
            const SizedBox(height: WebSpace.md),
            WebCard(
              padding: const EdgeInsets.fromLTRB(
                  WebSpace.md, WebSpace.lg, WebSpace.md, WebSpace.md),
              child: (stat == null || stat.hourly.isEmpty)
                  ? SizedBox(
                      height: 110,
                      child: Center(
                        child: Text(
                          'Monitoring appears after this model is used.',
                          style: ct.small,
                        ),
                      ),
                    )
                  : _HourBars(hours: stat.hourly),
            ),
            const SizedBox(height: WebSpace.xxl),
            Row(
              children: [
                Expanded(
                  child: Text(
                    allowed
                        ? 'This model is available on your current plan.'
                        : 'Upgrade to ${_tierLabel(required)} to use this model.',
                    style: ct.small,
                  ),
                ),
                const SizedBox(width: WebSpace.md),
                if (allowed)
                  WebButton(
                    label: 'Use this model',
                    icon: Icons.play_arrow_rounded,
                    onPressed: () {
                      Navigator.pop(ctx);
                      _useModel(context, model);
                    },
                  )
                else
                  WebButton(
                    label: 'Upgrade to ${_tierLabel(required)}',
                    icon: Icons.lock_open_rounded,
                    onPressed: () {
                      Navigator.pop(ctx);
                      WebNavIntent.openPricing(tier: required);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  await webCopy(context, model.modelId, 'Model ID');
                },
                icon: Icon(Icons.copy_rounded, size: 15, color: t.textMuted),
                label: Text('Copy model ID',
                    style: t.small.copyWith(color: t.textMuted)),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ModelCard extends StatelessWidget {
  const _ModelCard({
    required this.model,
    required this.userTier,
    required this.onOpen,
    required this.onUse,
    required this.onUpgrade,
  });

  final AdminModelInfo model;
  final String userTier;
  final VoidCallback onOpen;
  final VoidCallback onUse;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final required = _requiredTier(model);
    final allowed = model.allowsTier(userTier);
    return WebCard(
      onTap: onOpen,
      padding: const EdgeInsets.all(WebSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              VendorLogo(vendorId: model.vendor, size: 36),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(model.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.title.copyWith(fontSize: 14)),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(vendorFor(model.vendor).label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.small),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                              color: model.healthColor,
                              shape: BoxShape.circle),
                        ),
                        if (!model.isAvailable) ...[
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              model.healthLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.tiny.copyWith(
                                color: model.healthColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (!allowed)
                Icon(Icons.lock_outline_rounded,
                    size: 16, color: t.textFaint),
            ],
          ),
          const SizedBox(height: WebSpace.md),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              WebBadge(
                label: _tierLabel(required),
                color: _tierColor(t, required),
                dense: true,
                icon: required == 'free' ? null : Icons.lock_outline_rounded,
              ),
              WebBadge(
                label: model.usesCredits ? 'Credit' : 'Tokens',
                color: t.textMuted,
                dense: true,
              ),
              if (model.contextSize > 0)
                WebBadge(
                  label: '${_compactNumber(model.contextSize)} ctx',
                  color: t.textMuted,
                  dense: true,
                ),
              if (!model.rpmEnabled)
                WebBadge(label: 'No RPM', color: t.green, dense: true),
            ],
          ),
          const SizedBox(height: WebSpace.md),
          Text(
            'Input ${model.inputPriceLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.tiny.copyWith(color: t.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            'Output ${model.outputPriceLabel}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.tiny.copyWith(color: t.textMuted),
          ),
          const SizedBox(height: WebSpace.lg),
          Divider(height: 1, color: t.border),
          const SizedBox(height: WebSpace.md),
          Row(
            children: [
              Icon(
                !model.isAvailable
                    ? Icons.error_outline_rounded
                    : (allowed
                        ? Icons.check_circle_outline_rounded
                        : Icons.lock_outline_rounded),
                size: 15,
                color: !model.isAvailable
                    ? model.healthColor
                    : (allowed ? t.green : t.textFaint),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  !model.isAvailable
                      ? '${model.healthLabel} — unavailable right now'
                      : (allowed
                          ? 'Available'
                          : 'Requires ${_tierLabel(required)}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: !model.isAvailable
                        ? model.healthColor
                        : (allowed ? t.green : t.textMuted),
                  ),
                ),
              ),
              if (!model.isAvailable)
                WebButton(
                  label: model.healthLabel,
                  compact: true,
                  kind: WebButtonKind.secondary,
                  onPressed: null,
                )
              else if (allowed)
                WebButton(
                  label: 'Use model',
                  compact: true,
                  onPressed: onUse,
                )
              else
                WebButton(
                  label: 'Upgrade',
                  compact: true,
                  kind: WebButtonKind.secondary,
                  onPressed: onUpgrade,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HourBars extends StatelessWidget {
  const _HourBars({required this.hours});

  final List<CacheHourStat> hours;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return SizedBox(
      height: 120,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final h in hours)
            Expanded(
              child: Tooltip(
                message: '${h.label}\n${h.hits} hits · ${h.misses} misses\n'
                    '${h.hitRate.toStringAsFixed(0)}% cache hit',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        child: FractionallySizedBox(
                          alignment: Alignment.bottomCenter,
                          heightFactor: h.total == 0
                              ? 0.03
                              : (h.hitRate / 100).clamp(0.03, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: h.total == 0
                                  ? t.surfaceAlt
                                  : (h.hitRate >= 50 ? t.green : t.amber),
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(3)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(h.label.length >= 2 ? h.label.substring(0, 2) : '',
                          style: t.tiny.copyWith(fontSize: 8)),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModelsSkeleton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final cols = constraints.maxWidth >= 1120
          ? 3
          : (constraints.maxWidth >= 760 ? 2 : 1);
      const gap = WebSpace.lg;
      final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < cols * 2; i++)
            SizedBox(
              width: width,
              child: WebCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const WebSkeleton(height: 16, width: 150),
                    const SizedBox(height: 10),
                    const WebSkeleton(height: 12, width: 90),
                    const SizedBox(height: 18),
                    const WebSkeleton(height: 12),
                    const SizedBox(height: 8),
                    const WebSkeleton(height: 12, width: 180),
                  ],
                ),
              ),
            ),
        ],
      );
    });
  }
}

String _requiredTier(AdminModelInfo model) {
  final tiers = model.tierAccess.map((t) => t.trim().toLowerCase()).toSet();
  if (tiers.contains('pro')) return 'pro';
  if (tiers.contains('vip')) return 'vip';
  return 'free';
}

String _tierLabel(String tier) => switch (tier) {
      'pro' => 'PRO',
      'vip' => 'VIP',
      'free' => 'FREE',
      _ => tier.toUpperCase(),
    };

Color _tierColor(WebTokens t, String tier) => switch (tier) {
      'pro' => t.violet,
      'vip' => t.amber,
      'free' => t.green,
      _ => t.accent,
    };

String _compactNumber(num value) {
  final v = value.toDouble();
  if (v >= 1000000000) return '${(v / 1000000000).toStringAsFixed(1)}B';
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
  return v.toInt().toString();
}

String _dateLabel(DateTime d) => '${d.day}/${d.month}/${d.year}';
