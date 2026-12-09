import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/settings_controller.dart';
import '../../core/web_style.dart';
import '../../views/web/web_stats_widgets.dart';
import '../../widgets/web/web_ui.dart';

/// Web usage page: totals, daily chart, top models and recent activity.
class WebUsageView extends StatefulWidget {
  const WebUsageView({super.key});

  @override
  State<WebUsageView> createState() => _WebUsageViewState();
}

class _WebUsageViewState extends State<WebUsageView> {
  Timer? _usageTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Get.isRegistered<SettingsController>()) {
        Get.find<SettingsController>().loadUsageStats();
      }
    });
    _usageTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted) return;
      if (Get.isRegistered<SettingsController>()) {
        Get.find<SettingsController>().loadUsageStats(force: true);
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
    return WebPage(
      eyebrow: 'Platform',
      title: 'Usage',
      subtitle:
          'Requests, tokens, credit and errors for your account (from the gateway).',
      actions: [
        WebIconButton(
          icon: Icons.refresh_rounded,
          tooltip: 'Refresh usage now',
          onPressed: () =>
              Get.find<SettingsController>().loadUsageStats(force: true),
        ),
      ],
      child: Obx(() {
        final usage = settings.usageStats.value;
        final totals = usage?.totals;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _UsageStatCards(
              children: [
                WebStatCard(
                  label: 'Total requests',
                  value: compactNumber(totals?.requests ?? 0),
                  hint: 'Across all models',
                  icon: Icons.bolt_outlined,
                ),
                WebStatCard(
                  label: 'Total tokens',
                  value: compactNumber(totals?.tokens ?? 0),
                  hint: '${compactNumber(totals?.promptTokens ?? 0)} prompt · '
                      '${compactNumber(totals?.completionTokens ?? 0)} completion',
                  icon: Icons.data_usage_rounded,
                ),
                WebStatCard(
                  label: 'Credits',
                  value: '\$${(totals?.credits ?? 0).toStringAsFixed(2)}',
                  hint: 'Credits spent on requests',
                  icon: Icons.account_balance_wallet_outlined,
                  color: WebTokens.of(context).green,
                ),
                WebStatCard(
                  label: 'Errors',
                  value: '${totals?.errors ?? 0}',
                  hint: 'Failed requests',
                  icon: Icons.error_outline_rounded,
                  color: WebTokens.of(context).red,
                ),
              ],
            ),
            const SizedBox(height: WebSpace.section),
            WebSection(
              title: 'Daily usage',
              subtitle: 'Last 14 days (bar = requests)',
              child: WebCard(
                child: usage == null
                    ? const SizedBox(
                        height: 150,
                        child: Center(child: Text('Loading usage…')),
                      )
                    : UsageBars(days: usage.days),
              ),
            ),
            const SizedBox(height: WebSpace.section),
            _TwoColumn(
              left: WebSection(
                title: 'Top models',
                subtitle: 'Most used by this account',
                child: TopModels(models: usage?.models ?? const []),
              ),
              right: WebSection(
                title: 'Recent activity',
                subtitle: 'Latest gateway requests',
                child: RecentActivity(events: usage?.events ?? const []),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _UsageStatCards extends StatelessWidget {
  const _UsageStatCards({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final w = constraints.maxWidth;
      final cols = w >= 900 ? 4 : (w >= 500 ? 2 : 1);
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
