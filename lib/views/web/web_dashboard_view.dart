import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/home_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/web_style.dart';
import '../../services/dashboard_config_service.dart';
import '../../services/discord_service.dart';
import '../../views/web/web_stats_widgets.dart';
import '../../widgets/web/web_ui.dart';

/// Web dashboard: account summary, quota, credit, usage overview, service
/// status and recent activity. All numbers come from real services.
class WebDashboardView extends StatefulWidget {
  const WebDashboardView({super.key});

  @override
  State<WebDashboardView> createState() => _WebDashboardViewState();
}

class _WebDashboardViewState extends State<WebDashboardView> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Get.isRegistered<DashboardConfigService>()) {
        Get.find<DashboardConfigService>().ensureLoaded();
      }
      if (Get.isRegistered<SettingsController>()) {
        Get.find<SettingsController>().loadUsageStats();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();
    final ds = Get.isRegistered<DiscordService>()
        ? Get.find<DiscordService>()
        : null;
    final config = Get.isRegistered<DashboardConfigService>()
        ? Get.find<DashboardConfigService>()
        : null;
    final usage = settings.usageStats.value;

    return WebPage(
      eyebrow: 'Overview',
      title: 'Dashboard',
      subtitle:
          'Your account, quota, credit and platform activity at a glance.',
      actions: [
        WebButton(
          label: 'New chat',
          icon: Icons.add_comment_outlined,
          onPressed: () =>
              Get.find<HomeController>().changeTab(HomeController.chatTab),
        ),
      ],
      child: Obx(() {
        final user = ds?.sessionUser.value;
        final account = ds?.sessionAccount.value;
        final tier = (ds?.sessionTier.value.isNotEmpty == true
                ? ds!.sessionTier.value
                : (account?.tier ?? 'free'))
            .toLowerCase();
        final planName = tier == 'vip'
            ? 'VIP'
            : (tier == 'pro' ? 'PRO' : 'FREE');
        final maxTokens = settings.maxTokenBalance;
        final usedTokens = settings.tokenUsed.value;
        final quotaLeft =
            (maxTokens - usedTokens).clamp(0, maxTokens).toInt();
        final creditTotal =
            settings.creditBalance.value + settings.creditUsed.value;
        final models = config?.models ?? const <AdminModelInfo>[];
        final online = models
            .where((m) => m.healthStatus.toLowerCase() == 'online')
            .length;
        final expiry = account?.plan?.expiresAt ?? 0;

        final t = WebTokens.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (user == null) ...[
              _SignInBanner(onPressed: () => ds?.beginLogin()),
              const SizedBox(height: WebSpace.xxl),
            ],
            _StatCards(
              children: [
                WebStatCard(
                  label: 'Current plan',
                  value: planName,
                  hint: expiry > 0
                      ? 'Active until ${_dateLabel(DateTime.fromMillisecondsSinceEpoch(expiry))}'
                      : 'No active membership',
                  icon: Icons.workspace_premium_outlined,
                  color: tier == 'free' ? null : t.violet,
                  trailing: tier == 'free'
                      ? WebButton(
                          label: 'Upgrade',
                          compact: true,
                          kind: WebButtonKind.secondary,
                          onPressed: () =>
                              Get.find<HomeController>().changeTab(
                                  HomeController.plansTab),
                        )
                      : WebBadge(
                          label: planName,
                          color: t.violet,
                          dense: true,
                        ),
                ),
                WebStatCard(
                  label: 'Token quota',
                  value: '$quotaLeft',
                  hint: '$usedTokens of $maxTokens used',
                  icon: Icons.data_usage_rounded,
                  progress: maxTokens == 0 ? null : quotaLeft / maxTokens,
                  color: quotaLeft == 0 ? t.red : null,
                ),
                WebStatCard(
                  label: 'AI credit',
                  value: '\$${settings.creditBalance.value.toStringAsFixed(2)}',
                  hint: '\$${settings.creditUsed.value.toStringAsFixed(2)} used'
                      '${creditTotal > 0 ? ' of \$${creditTotal.toStringAsFixed(2)}' : ''}',
                  icon: Icons.account_balance_wallet_outlined,
                  color: t.green,
                ),
                WebStatCard(
                  label: 'Requests',
                  value: compactNumber(usage?.totals.requests ?? 0),
                  hint: usage == null
                      ? 'Sign in to load usage'
                      : '${compactNumber(usage.totals.tokens)} tokens · '
                          '${usage.totals.errors} errors',
                  icon: Icons.bolt_outlined,
                  color: t.amber,
                ),
              ],
            ),
            const SizedBox(height: WebSpace.section),
            _TwoColumn(
              left: WebSection(
                title: 'Usage overview',
                subtitle: 'Requests over the last 14 recorded days',
                trailing: WebButton(
                  label: 'Details',
                  kind: WebButtonKind.ghost,
                  compact: true,
                  onPressed: () =>
                      Get.find<HomeController>().changeTab(
                          HomeController.settingsTab),
                ),
                child: WebCard(
                  child: usage == null
                      ? const SizedBox(
                          height: 150,
                          child: Center(child: Text('Loading usage…')),
                        )
                      : UsageBars(days: usage.days),
                ),
              ),
              right: WebSection(
                title: 'Platform status',
                subtitle: 'Live gateway and model availability',
                child: WebCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _StatusRow(
                        label: 'Gateway',
                        value: 'Operational',
                        color: t.green,
                      ),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: t.border),
                      const SizedBox(height: 10),
                      _StatusRow(
                        label: 'Models online',
                        value: models.isEmpty ? '—' : '$online / ${models.length}',
                        color: models.isEmpty
                            ? t.textMuted
                            : (online == models.length
                                ? t.green
                                : t.amber),
                      ),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: t.border),
                      const SizedBox(height: 10),
                      _StatusRow(
                        label: 'Request quota',
                        value: 'See Settings → Account',
                        color: t.text,
                      ),
                      const SizedBox(height: 14),
                      Text(
                        settings.gatewayBaseUrl,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.mono.copyWith(
                            fontSize: 11.5, color: t.textFaint),
                      ),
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
                  kind: WebButtonKind.ghost,
                  compact: true,
                  onPressed: () =>
                      Get.find<HomeController>().changeTab(
                          HomeController.modelsTab),
                ),
                child: TopModels(models: usage?.models ?? const []),
              ),
              right: WebSection(
                title: 'Recent activity',
                subtitle: 'Latest gateway requests',
                trailing: WebButton(
                  label: 'Usage log',
                  kind: WebButtonKind.ghost,
                  compact: true,
                  onPressed: () =>
                      Get.find<HomeController>().changeTab(
                          HomeController.settingsTab),
                ),
                child: RecentActivity(events: usage?.events ?? const []),
              ),
            ),
            const SizedBox(height: WebSpace.section),
            _QuickActions(
              onChat: () =>
                  Get.find<HomeController>().changeTab(HomeController.chatTab),
              onModels: () =>
                  Get.find<HomeController>().changeTab(HomeController.modelsTab),
              onApi: () =>
                  Get.find<HomeController>().changeTab(HomeController.chatTab),
              onUpgrade: () =>
                  Get.find<HomeController>().changeTab(
                      HomeController.plansTab),
            ),
          ],
        );
      }),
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
        children: [
          for (final child in children) SizedBox(width: width, child: child),
        ],
      );
    });
  }
}

class _TwoColumn extends StatelessWidget {
  const _TwoColumn({
    required this.left,
    required this.right,
  });

  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth < 860) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            left,
            const SizedBox(height: WebSpace.section),
            right,
          ],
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
  const _StatusRow({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(label, style: t.small)),
        Text(
          value,
          style: t.body.copyWith(
              fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
        ),
      ],
    );
  }
}

class _SignInBanner extends StatelessWidget {
  const _SignInBanner({required this.onPressed});

  final VoidCallback onPressed;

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
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Sign in to unlock your account',
                  style: t.h2.copyWith(fontSize: 15),
                ),
                const SizedBox(height: 3),
                Text(
                  'Quota, AI credit, API keys and usage history are tied to '
                  'your Discord account.',
                  style: t.small,
                ),
              ],
            ),
          ),
          WebButton(
            label: 'Continue with Discord',
            icon: Icons.login_rounded,
            onPressed: onPressed,
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.onChat,
    required this.onModels,
    required this.onApi,
    required this.onUpgrade,
  });

  final VoidCallback onChat;
  final VoidCallback onModels;
  final VoidCallback onApi;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final actions = [
      (Icons.forum_outlined, 'Start a chat', 'Ask any available model', onChat),
      (Icons.grid_view_outlined, 'Browse models', 'Filter by vendor and tier', onModels),
      (Icons.terminal_outlined, 'API access', 'Keys, endpoint and docs', onApi),
      (Icons.workspace_premium_outlined, 'Upgrade plan', 'Compare PRO and VIP', onUpgrade),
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
                onTap: a.$4,
                padding: const EdgeInsets.all(WebSpace.lg),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: t.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(a.$1, size: 17, color: t.textMuted),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.title.copyWith(fontSize: 13)),
                          const SizedBox(height: 2),
                          Text(a.$3,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.tiny),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_rounded,
                        size: 15, color: t.textFaint),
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
