import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/chat_controller.dart';
import '../../controllers/code_workspace_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/web_style.dart';
import '../../models/usage_stats.dart';
import '../../services/dashboard_config_service.dart';
import '../../services/discord_service.dart';
import '../../views/web/web_nav_intent.dart';
import '../../views/web/web_stats_widgets.dart';
import '../../widgets/web/web_ui.dart';

/// Web dashboard: account summary, quota, credit, usage overview, service
/// status and recent activity. Guests get a usable dashboard with a sign-in
/// CTA and working shortcuts — nothing is dead/unclickable.
class WebDashboardView extends StatefulWidget {
  const WebDashboardView({super.key});

  @override
  State<WebDashboardView> createState() => _WebDashboardViewState();
}

class _WebDashboardViewState extends State<WebDashboardView> {
  Timer? _usageTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Get.isRegistered<DashboardConfigService>()) {
        Get.find<DashboardConfigService>().ensureLoaded();
      }
      if (Get.isRegistered<SettingsController>()) {
        final s = Get.find<SettingsController>();
        s.ensureApiKeyStatusLoaded();
        s.loadUsageStats();
        _usageTimer = Timer.periodic(const Duration(seconds: 15), (_) {
          if (!mounted) return;
          if (Get.isRegistered<SettingsController>()) {
            Get.find<SettingsController>().loadUsageStats(force: true);
          }
          if (Get.isRegistered<DashboardConfigService>()) {
            Get.find<DashboardConfigService>().refreshCacheStats();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    _usageTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();
    final ds = Get.isRegistered<DiscordService>() ? Get.find<DiscordService>() : null;
    final config = Get.isRegistered<DashboardConfigService>()
        ? Get.find<DashboardConfigService>()
        : null;
    final t = WebTokens.of(context);

    return WebPage(
      eyebrow: 'Overview',
      title: 'Dashboard',
      subtitle: 'Your account, quota, credit and platform activity at a glance.',
      actions: [
        WebButton(
          label: 'New chat',
          icon: Icons.add_comment_outlined,
          onPressed: () {
            // Buat session percakapan baru dulu — ini yang membuat editor
            // memuat grup file baru, bukan kode chat sebelumnya.
            if (Get.isRegistered<ChatController>()) {
              Get.find<ChatController>().createNewChat();
            } else if (Get.isRegistered<CodeWorkspaceController>()) {
              Get.find<CodeWorkspaceController>().clearProject();
            }
            WebNavIntent.go(1);
          },
        ),
      ],
      child: Obx(() {
        final usage = settings.usageStats.value;
        final user = ds?.sessionUser.value;
        final account = ds?.sessionAccount.value;
        final isGuest = user == null;
        final tier = (ds?.sessionTier.value.isNotEmpty == true
                ? ds!.sessionTier.value
                : (account?.tier ?? 'free'))
            .toLowerCase();
        final planName = isGuest ? 'GUEST' : (tier == 'vip' ? 'VIP' : tier == 'pro' ? 'PRO' : 'FREE');
        final maxTokens = settings.maxTokenBalance;
        final usedTokens = settings.tokenUsed.value;
        final quotaLeft = (maxTokens - usedTokens).clamp(0, maxTokens).toInt();
        final creditTotal = settings.creditBalance.value + settings.creditUsed.value;
        final models = config?.models ?? const <AdminModelInfo>[];
        final online = models.where((m) => m.isAvailable).length;
        final expiry = account?.plan?.expiresAt ?? 0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isGuest) ...[
              _GuestBanner(onSignIn: () => ds?.beginLogin()),
              const SizedBox(height: WebSpace.xxl),
            ],
            _StatCards(
              children: [
                WebStatCard(
                  label: 'Current plan',
                  value: planName,
                  hint: isGuest
                      ? 'Guest access · sign in to unlock more'
                      : (expiry > 0
                          ? 'Active until ${_dateLabel(DateTime.fromMillisecondsSinceEpoch(expiry))}'
                          : 'No active membership'),
                  icon: Icons.workspace_premium_outlined,
                  color: isGuest ? t.textMuted : (tier == 'free' ? null : t.violet),
                  onTap: () => WebNavIntent.go(5),
                  trailing: tier == 'free' || isGuest
                      ? WebBadge(label: 'Upgrade', color: t.amber, dense: true)
                      : WebBadge(label: planName, color: t.violet, dense: true),
                ),
                WebStatCard(
                  label: 'Token quota',
                  value: compactNumber(quotaLeft),
                  hint: isGuest
                      ? '${compactNumber(ds?.serverGuestTokenBalance.value ?? 0)} guest tokens available'
                      : '${compactNumber(usedTokens)} of ${compactNumber(maxTokens)} used',
                  icon: Icons.data_usage_rounded,
                  progress: maxTokens == 0 ? null : quotaLeft / maxTokens,
                  color: quotaLeft == 0 ? t.red : null,
                  onTap: () => WebNavIntent.go(1),
                ),
                WebStatCard(
                  label: 'AI credit',
                  value: '\$${settings.creditBalance.value.toStringAsFixed(2)}',
                  hint: isGuest
                      ? 'Sign in to view your credit'
                      : '\$${settings.creditUsed.value.toStringAsFixed(2)} used'
                          '${creditTotal > 0 ? ' of \$${creditTotal.toStringAsFixed(2)}' : ''}',
                  icon: Icons.account_balance_wallet_outlined,
                  color: isGuest ? t.textMuted : t.green,
                  onTap: () => WebNavIntent.go(5),
                ),
                WebStatCard(
                  label: 'Requests',
                  value: compactNumber(usage?.totals.requests ?? 0),
                  hint: isGuest
                      ? 'Sign in to load usage history'
                      : (usage == null
                          ? 'Loading…'
                          : '${compactNumber(usage.totals.tokens)} tokens · ${usage.totals.errors} errors'),
                  icon: Icons.bolt_outlined,
                  color: isGuest ? t.textMuted : t.amber,
                  onTap: () => WebNavIntent.go(4),
                ),
              ],
            ),
            const SizedBox(height: WebSpace.section),
            _TwoColumn(
              left: WebSection(
                title: 'Usage overview',
                subtitle: 'Requests over the last 14 recorded days',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    WebIconButton(
                      icon: Icons.refresh_rounded,
                      tooltip: 'Refresh usage now',
                      tiny: true,
                      onPressed: () =>
                          Get.find<SettingsController>().loadUsageStats(force: true),
                    ),
                    const SizedBox(width: WebSpace.sm),
                    WebButton(
                      label: 'Details',
                      kind: WebButtonKind.secondary,
                      compact: true,
                      onPressed: () => WebNavIntent.go(4),
                    ),
                  ],
                ),
                child: WebCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isGuest)
                        _GuestHint(
                          'Sign in to see your requests, tokens and credit.',
                          onSignIn: () => ds?.beginLogin(),
                        )
                      else if (usage == null)
                        const SizedBox(
                          height: 150,
                          child: Center(child: Text('Loading usage…')),
                        )
                      else ...[
                        UsageBars(days: usage.days),
                        const SizedBox(height: WebSpace.md),
                        Divider(height: 1, color: t.border),
                        const SizedBox(height: WebSpace.md),
                        _OverviewTotals(totals: usage.totals),
                      ],
                    ],
                  ),
                ),
              ),
              right: WebSection(
                title: 'Platform status',
                subtitle: 'Live gateway and model availability',
                child: WebCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _StatusRow(label: 'Gateway', value: 'Operational', color: t.green),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: t.border),
                      const SizedBox(height: 10),
                      _StatusRow(
                        label: 'Models online',
                        value: models.isEmpty ? '—' : '$online / ${models.length}',
                        color: models.isEmpty
                            ? t.textMuted
                            : (online == models.length ? t.green : t.amber),
                      ),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: t.border),
                      const SizedBox(height: 10),
                      _StatusRow(
                        label: isGuest ? 'Guest tokens' : 'Token used',
                        value: isGuest
                            ? '${compactNumber(ds?.serverGuestTokenBalance.value ?? 0)} guest'
                            : '${compactNumber(settings.tokenUsed.value)} / ${compactNumber(settings.maxTokenBalance)}',
                        color: t.text,
                      ),
                      const SizedBox(height: 14),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: WebSpace.section),
            _TwoColumn(
              left: WebSection(
                title: 'Top models',
                subtitle: 'Most used by this account',
                trailing: WebButton(
                  label: 'Catalog',
                  kind: WebButtonKind.secondary,
                  compact: true,
                  onPressed: () => WebNavIntent.go(2),
                ),
                child: isGuest
                    ? _GuestHint('Browse the model catalog as a guest.', onOpenCatalog: () => WebNavIntent.go(2))
                    : TopModels(models: usage?.models ?? const []),
              ),
              right: WebSection(
                title: 'Recent activity',
                subtitle: 'Latest gateway requests',
                trailing: WebButton(
                  label: 'Usage log',
                  kind: WebButtonKind.secondary,
                  compact: true,
                  onPressed: () => WebNavIntent.go(4),
                ),
                child: isGuest
                    ? _GuestHint('Sign in to see recent requests.', onSignIn: () => ds?.beginLogin())
                    : RecentActivity(events: usage?.events ?? const []),
              ),
            ),
            const SizedBox(height: WebSpace.section),
            _QuickActions(),
          ],
        );
      }),
    );
  }
}

class _OverviewTotals extends StatelessWidget {
  const _OverviewTotals({required this.totals});

  final UsageTotals totals;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final items = [
      ('Requests', compactNumber(totals.requests)),
      ('Prompt', compactNumber(totals.promptTokens)),
      ('Output', compactNumber(totals.completionTokens)),
      ('Credit', '\$${totals.credits.toStringAsFixed(2)}'),
      ('Errors', '${totals.errors}'),
    ];
    return Wrap(
      spacing: WebSpace.md,
      runSpacing: WebSpace.sm,
      children: [
        for (final item in items)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(item.$1, style: t.tiny),
              const SizedBox(height: 2),
              Text(item.$2,
                  style: t.title.copyWith(fontSize: 13, color: t.text)),
            ],
          ),
      ],
    );
  }
}

class _GuestBanner extends StatelessWidget {
  const _GuestBanner({required this.onSignIn});

  final VoidCallback onSignIn;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(WebSpace.xl),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [t.accentSoft, t.violetSoft],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: WebRadius.card,
        border: Border.all(color: t.accent.withValues(alpha: 0.3)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: WebSpace.lg,
        runSpacing: WebSpace.md,
        children: [
          Icon(Icons.auto_awesome_rounded, color: t.accent, size: 22),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('You are browsing as a guest', style: t.h2.copyWith(fontSize: 15)),
                const SizedBox(height: 3),
                Text(
                  'You can still chat and browse models. Sign in with Discord '
                  'to save history, use API keys and see your credit.'
                  , style: t.small,
                ),
              ],
            ),
          ),
          WebButton(label: 'Continue with Discord', icon: Icons.login_rounded, onPressed: onSignIn),
        ],
      ),
    );
  }
}

class _GuestHint extends StatelessWidget {
  const _GuestHint(this.message, {this.onSignIn, this.onOpenCatalog});

  final String message;
  final VoidCallback? onSignIn;
  final VoidCallback? onOpenCatalog;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return SizedBox(
      height: 150,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(message, textAlign: TextAlign.center, style: t.bodyMuted),
          const SizedBox(height: WebSpace.md),
          if (onSignIn != null)
            WebButton(label: 'Sign in', compact: true, onPressed: onSignIn)
          else if (onOpenCatalog != null)
            WebButton(
              label: 'Open catalog',
              compact: true,
              kind: WebButtonKind.secondary,
              onPressed: onOpenCatalog,
            ),
        ],
      ),
    );
  }
}

class _StatCards extends StatelessWidget {
  const _StatCards({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final cols = w >= 1120 ? 4 : (w >= 620 ? 2 : 1);
      const gap = WebSpace.lg;
      final width = (w - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final child in children) SizedBox(width: width, child: child)],
      );
    });
  }
}

class _TwoColumn extends StatelessWidget {
  const _TwoColumn({required this.left, required this.right});

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 860) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: WebSpace.section), right],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 5, child: left),
          const SizedBox(width: WebSpace.xxl),
          Expanded(flex: 4, child: right),
        ],
      );
    });
  }
}

class _StatusRow extends StatelessWidget {
  const _StatusRow({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Row(
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Expanded(child: Text(label, style: t.small)),
        Text(value, style: t.body.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final actions = [
      (Icons.forum_outlined, 'Start a chat', 'Ask any available model', 1),
      (Icons.grid_view_outlined, 'Browse models', 'Filter by vendor and tier', 2),
      (Icons.terminal_outlined, 'API access', 'Keys, endpoint and docs', 3),
      (Icons.workspace_premium_outlined, 'Upgrade plan', 'Compare PRO and VIP', 5),
    ];
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final cols = w >= 1000 ? 4 : (w >= 620 ? 2 : 1);
      const gap = WebSpace.md;
      final width = (w - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final a in actions)
            SizedBox(
              width: width,
              child: WebCard(
                onTap: () => WebNavIntent.go(a.$4),
                padding: const EdgeInsets.all(WebSpace.lg),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: t.accentSoft, borderRadius: BorderRadius.circular(10)),
                      child: Icon(a.$1, size: 17, color: t.accentText),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.title.copyWith(fontSize: 13)),
                          const SizedBox(height: 2),
                          Text(a.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.tiny),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_rounded, size: 15, color: t.textFaint),
                  ],
                ),
              ),
            ),
        ],
      );
    });
  }
}

String _dateLabel(DateTime d) => '${d.day}/${d.month}/${d.year}';
