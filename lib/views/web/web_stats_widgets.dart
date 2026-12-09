import 'package:flutter/material.dart';

import '../../core/web_style.dart';
import '../../models/usage_stats.dart';

/// Shared widgets for usage-derived data (dashboard, usage page).
/// All data comes from the gateway (`UsageStats`) — no mock data.

String compactNumber(num value) {
  final v = value.toDouble();
  if (v >= 1000000000) return '${(v / 1000000000).toStringAsFixed(1)}B';
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(1)}K';
  if (v == v.roundToDouble()) return v.toInt().toString();
  return v.toStringAsFixed(2);
}

String _dateShort(DateTime d) => '${d.day}/${d.month}';

String _timeAgo(DateTime time) {
  final diff = DateTime.now().difference(time);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24) return '${diff.inHours}h ago';
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  return '${time.day}/${time.month}/${time.year}';
}

/// Daily bar list (last 14 days) for the usage overview and usage page.
class UsageBars extends StatelessWidget {
  const UsageBars({super.key, required this.days});

  final List<UsageDay> days;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    if (days.isEmpty) {
      return const SizedBox(
        height: 120,
        child: Center(child: Text('No usage recorded yet.')),
      );
    }
    final recent = days.length > 14 ? days.sublist(days.length - 14) : days;
    final maxValue = recent.fold<int>(
        1, (m, d) => d.requests > m ? d.requests : m);
    return SizedBox(
      height: 150,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < recent.length; i++)
            Expanded(
              child: Tooltip(
                message:
                    '${_dateShort(recent[i].date)}\n${recent[i].requests} requests\n'
                    '${compactNumber(recent[i].tokens)} tokens',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        recent[i].requests == 0
                            ? ''
                            : compactNumber(recent[i].requests),
                        style: t.tiny.copyWith(fontSize: 9.5),
                      ),
                      const SizedBox(height: 4),
                      Flexible(
                        child: FractionallySizedBox(
                          alignment: Alignment.bottomCenter,
                          heightFactor: (recent[i].requests / maxValue)
                              .clamp(0.02, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              color: t.accent,
                              borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(4)),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        i % 3 == 0 ? _dateShort(recent[i].date) : '',
                        style: t.tiny.copyWith(fontSize: 9),
                      ),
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

/// Top models by request count (max 4).
class TopModels extends StatelessWidget {
  const TopModels({super.key, required this.models});

  final List<UsageModelStat> models;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final sorted = [...models]..sort((a, b) => b.requests - a.requests);
    final top = sorted.take(4).toList();
    if (top.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('No model usage yet.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < top.length; i++) ...[
          if (i > 0)
            Divider(height: 1, indent: 16, endIndent: 16, color: t.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.accentSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('${i + 1}',
                      style: t.tiny.copyWith(color: t.accentText)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(top[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.title.copyWith(fontSize: 12.5)),
                      const SizedBox(height: 1),
                      Text(
                        '${compactNumber(top[i].requests)} requests · '
                        '${compactNumber(top[i].tokens)} tokens',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.tiny,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Recent activity list (max 5).
class RecentActivity extends StatelessWidget {
  const RecentActivity({super.key, required this.events});

  final List<UsageEvent> events;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final recent = events.take(5).toList();
    if (recent.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text('No requests recorded yet.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < recent.length; i++) ...[
          if (i > 0)
            Divider(height: 1, indent: 16, endIndent: 16, color: t.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(
                  recent[i].ok
                      ? Icons.check_circle_outline_rounded
                      : Icons.error_outline_rounded,
                  size: 16,
                  color: recent[i].ok ? t.green : t.red,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(recent[i].modelName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.title.copyWith(fontSize: 12.5)),
                      Text(
                        '${_timeAgo(recent[i].time)} · '
                        '${compactNumber(recent[i].tokens)} tokens'
                        '${recent[i].credits > 0 ? ' · \$${recent[i].credits.toStringAsFixed(4)}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.tiny,
                      ),
                      if (!recent[i].ok && recent[i].error.isNotEmpty)
                        Text(recent[i].error,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.tiny.copyWith(color: t.red)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
