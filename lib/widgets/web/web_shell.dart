import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controllers/code_workspace_controller.dart';
import '../../controllers/home_controller.dart';
import '../../controllers/settings_controller.dart';
import '../../core/routes.dart';
import '../../core/web_style.dart';
import '../../services/discord_service.dart';
import '../../services/plans_service.dart';
import '../../views/chat_view.dart';
import '../../views/web/web_api_view.dart';
import '../../views/web/web_dashboard_view.dart';
import '../../views/web/web_editor_view.dart';
import '../../views/web/web_models_view.dart';
import '../../views/web/web_nav_intent.dart';
import '../../views/web/web_pricing_view.dart';
import '../../views/web/web_settings_view.dart';
import '../../views/web/web_usage_view.dart';
import '../chat_drawer.dart';
import '../web/web_ui.dart';

/// Responsif web shell: sidebar di desktop, icon rail di tablet, bottom bar
/// di mobile. Tujuh tab utama + akses ke halaman bawaan (Portfolio, Log)
/// lewat menu More.
class WebShell extends StatefulWidget {
  const WebShell({super.key});

  @override
  State<WebShell> createState() => _WebShellState();
}

class _WebShellState extends State<WebShell> {
  static const List<String> labels = [
    'Dashboard',
    'Chat',
    'Models',
    'API',
    'Usage',
    'Pricing',
    'Settings',
  ];
  static const List<IconData> icons = [
    Icons.space_dashboard_outlined,
    Icons.chat_bubble_outline_rounded,
    Icons.layers_outlined,
    Icons.terminal_outlined,
    Icons.insights_outlined,
    Icons.sell_outlined,
    Icons.settings_outlined,
  ];
  static const List<IconData> activeIcons = [
    Icons.space_dashboard_rounded,
    Icons.chat_bubble_rounded,
    Icons.layers_rounded,
    Icons.terminal_rounded,
    Icons.insights_rounded,
    Icons.sell_rounded,
    Icons.settings_rounded,
  ];
  /// Judul grup per tab (indeks sama dengan [labels]). String kosong berarti
  /// tab tersebut tidak memulai grup baru. Panjangnya WAJIB sama dengan
  /// [labels] — dulu hanya 3 entri sementara loop memakai indeks 0..6,
  /// sehingga sidebar desktop crash dan semua tombol navigasi hilang.
  static const List<String> groups = [
    'Workspace', // Dashboard
    'Workspace', // Chat
    'Platform', // Models
    'Platform', // API
    'Platform', // Usage
    'Platform', // Pricing
    'Platform', // Settings
  ];

  StreamSubscription<int>? _tabSub;
  StreamSubscription<int>? _oldTabSub;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _current = WebNavIntent.activeTab.value;
    _tabSub = WebNavIntent.activeTab.listen((tab) {
      if (mounted && tab != _current) setState(() => _current = tab);
    });
    // drawer riwayat chat memanggil HomeController.changeTab — sinkronkan
    // supaya shell ikut berpindah.
    if (Get.isRegistered<HomeController>()) {
      _oldTabSub = Get.find<HomeController>().currentTab.listen((old) {
        final shellTab = WebNavIntent.shellTabForOld(old);
        if (shellTab != null && WebNavIntent.activeTab.value != shellTab) {
          WebNavIntent.go(shellTab);
        }
      });
    }
  }

  @override
  void dispose() {
    _tabSub?.cancel();
    _oldTabSub?.cancel();
    super.dispose();
  }

  void _openHistory() {
    if (_current != 1) WebNavIntent.go(1);
    final home = Get.find<HomeController>();
    // Beri frame untuk berpindah tab dulu, lalu buka drawer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      home.openSidebar();
    });
  }

  void _openLegacy(String route) {
    if (Get.isRegistered<HomeController>()) Get.find<HomeController>().closeSidebar();
    Get.toNamed(route);
  }

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final home = Get.find<HomeController>();
    final workspace = Get.isRegistered<CodeWorkspaceController>()
        ? Get.find<CodeWorkspaceController>()
        : null;
    return Obx(() {
      final editorVisible = workspace?.isEditorVisible ?? false;
      final tab = _current;
      // Proyek dihapus / tab ditutup saat Editor aktif → kembali ke Chat.
      if (tab == WebNavIntent.editorTab && !editorVisible) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (WebNavIntent.activeTab.value == WebNavIntent.editorTab) {
            WebNavIntent.activeTab.value = 1;
          }
        });
      }
      final content = IndexedStack(
        index: tab,
        children: const [
          WebDashboardView(),
          ChatView(),
          WebModelsView(),
          WebApiView(),
          WebUsageView(),
          WebPricingView(),
          WebSettingsView(),
          WebEditorView(),
        ],
      );
      return Scaffold(
        key: home.scaffoldKey, // riwayat chat (drawer) jalan lagi
        backgroundColor: t.bg,
        drawer: const ChatDrawer(),
        drawerScrimColor: t.bg.withValues(alpha: t.isDark ? 0.7 : 0.35),
        drawerEnableOpenDragGesture: tab == 1,
        drawerEdgeDragWidth: 24,
        body: LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (width >= WebBreakpoints.desktop) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SideNav(
                  current: tab,
                  editorVisible: editorVisible,
                  onHistory: _openHistory,
                  onLegacy: _openLegacy,
                ),
                VerticalDivider(width: 1, thickness: 1, color: t.border),
                Expanded(child: content),
              ],
            );
          }
          if (width >= WebBreakpoints.tablet) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _SideNav(
                  current: tab,
                  editorVisible: editorVisible,
                  rail: true,
                  onHistory: _openHistory,
                  onLegacy: _openLegacy,
                ),
                VerticalDivider(width: 1, thickness: 1, color: t.border),
                Expanded(child: content),
              ],
            );
          }
          return Column(
            children: [
              Expanded(child: content),
              _BottomNav(
                current: tab,
                editorVisible: editorVisible,
                onHistory: _openHistory,
                onLegacy: _openLegacy,
              ),
            ],
          );
        }),
      );
    });
  }
}

class _SideNav extends StatelessWidget {
  const _SideNav({
    required this.current,
    required this.editorVisible,
    required this.onHistory,
    required this.onLegacy,
    this.rail = false,
  });

  final int current;
  final bool editorVisible;
  final VoidCallback onHistory;
  final void Function(String) onLegacy;
  final bool rail;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final entries = <_NavEntry>[
      for (var i = 0; i < _WebShellState.labels.length; i++)
        _NavEntry(
          tab: i,
          label: _WebShellState.labels[i],
          icon: _WebShellState.icons[i],
          activeIcon: _WebShellState.activeIcons[i],
          group: _WebShellState.groups[i],
        ),
    ];
    if (editorVisible) {
      entries.insert(
        2,
        const _NavEntry(
          tab: WebNavIntent.editorTab,
          label: 'Editor',
          icon: Icons.code_outlined,
          activeIcon: Icons.code_rounded,
          group: 'Workspace',
        ),
      );
    }
    return Container(
      width: rail ? 78 : 240,
      color: t.bgElevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                rail ? 0 : WebSpace.lg, WebSpace.xl, rail ? 0 : WebSpace.lg, WebSpace.lg),
            child: rail
                ? Column(
                    children: [
                      const Center(child: _LogoMark(size: 34)),
                      const SizedBox(height: WebSpace.md),
                      WebIconButton(
                        icon: Icons.history_rounded,
                        tooltip: 'Chat history',
                        tiny: true,
                        onPressed: onHistory,
                      ),
                    ],
                  )
                : Row(
                    children: [
                      const _LogoMark(size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PiercingBlow',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                                color: t.text,
                              ),
                            ),
                            Text('AI Platform', style: t.tiny),
                          ],
                        ),
                      ),
                      WebIconButton(
                        icon: Icons.history_rounded,
                        tooltip: 'Chat history',
                        tiny: true,
                        onPressed: onHistory,
                      ),
                    ],
                  ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: rail ? 10 : 12),
              children: [
                for (var i = 0; i < entries.length; i++) ...[
                  if (!rail &&
                      i > 0 &&
                      entries[i].group != entries[i - 1].group &&
                      entries[i].group.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                      child:
                          Text(entries[i].group.toUpperCase(), style: t.tiny),
                    ),
                  _NavButton(
                    label: entries[i].label,
                    icon: entries[i].icon,
                    activeIcon: entries[i].activeIcon,
                    selected: current == entries[i].tab,
                    onTap: () => WebNavIntent.go(entries[i].tab),
                    rail: rail,
                    showSale: entries[i].tab == 5,
                  ),
                ],
                if (!rail) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(10, 18, 10, 8),
                    child: Text('BUILT-IN', style: t.tiny),
                  ),
                  _NavButton(
                    label: 'Portfolio',
                    icon: Icons.person_outline_rounded,
                    activeIcon: Icons.person_rounded,
                    selected: false,
                    onTap: () => onLegacy(AppRoutes.portfolio),
                    rail: false,
                  ),
                  _NavButton(
                    label: 'Logs',
                    icon: Icons.article_outlined,
                    activeIcon: Icons.article_rounded,
                    selected: false,
                    onTap: () => onLegacy(AppRoutes.log),
                    rail: false,
                  ),
                ],
              ],
            ),
          ),
          if (!rail) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: const _AccountCard(),
            ),
            const SizedBox(height: WebSpace.md),
          ],
          const SizedBox(height: WebSpace.xs),
        ],
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.onTap,
    this.rail = false,
    this.showSale = false,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;
  final bool rail;
  final bool showSale;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    Widget child;
    if (rail) {
      child = Tooltip(
        message: label,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Icon(selected ? activeIcon : icon,
                size: 20, color: selected ? t.accentText : t.textMuted),
          ),
        ),
      );
    } else {
      child = Row(
        children: [
          Icon(selected ? activeIcon : icon,
              size: 18, color: selected ? t.accentText : t.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                letterSpacing: -0.1,
                color: selected ? t.text : t.textMuted,
              ),
            ),
          ),
          if (showSale)
            Obx(() {
              final svc = Get.find<PlansService>();
              if (!svc.anySaleActive.value) return const SizedBox.shrink();
              return WebBadge(label: 'SALE', color: t.amber, dense: true);
            }),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: selected ? t.accentSoft : Colors.transparent,
        borderRadius: WebRadius.control,
        child: InkWell(
          borderRadius: WebRadius.control,
          onTap: onTap,
          child: Container(
            height: 40,
            padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 10),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _LogoMark extends StatelessWidget {
  const _LogoMark({this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [t.accent, t.violet],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(Icons.bolt_rounded,
          size: size * 0.58, color: const Color(0xFF04121A)),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard();

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    if (!Get.isRegistered<DiscordService>()) return const SizedBox.shrink();
    final ds = Get.find<DiscordService>();
    final settings = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;
    return Obx(() {
      final user = ds.sessionUser.value;
      final account = ds.sessionAccount.value;
      final tier = (ds.sessionTier.value.isNotEmpty
              ? ds.sessionTier.value
              : (account?.tier ?? 'free'))
          .toUpperCase();
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: WebRadius.card,
          border: Border.all(color: t.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: t.accentSoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    (user?.username.isNotEmpty == true ? user!.username.substring(0, 1) : 'G')
                        .toUpperCase(),
                    style: GoogleFonts.inter(
                        fontSize: 13, fontWeight: FontWeight.w700, color: t.accentText),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.username ?? 'Guest',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.title.copyWith(fontSize: 12.5),
                      ),
                      const SizedBox(height: 1),
                      Text(user == null ? 'Not signed in' : tier,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: t.tiny),
                    ],
                  ),
                ),
                if (user == null)
                  WebIconButton(
                    icon: Icons.login_rounded,
                    tooltip: 'Sign in with Discord',
                    tiny: true,
                    onPressed: () => ds.beginLogin(),
                  )
                else
                  WebIconButton(
                    icon: Icons.tune_rounded,
                    tooltip: 'Account settings',
                    tiny: true,
                    onPressed: () => WebNavIntent.go(6),
                  ),
              ],
            ),
            if (settings != null && settings.appVersion.value.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('v${settings.appVersion.value}', style: t.tiny),
            ],
          ],
        ),
      );
    });
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.current,
    required this.editorVisible,
    required this.onHistory,
    required this.onLegacy,
  });

  final int current;
  final bool editorVisible;
  final VoidCallback onHistory;
  final void Function(String) onLegacy;

  static const List<String> primaryLabels = ['Dashboard', 'Chat', 'Models', 'Pricing'];
  static const List<IconData> primaryIcons = [
    Icons.space_dashboard_outlined,
    Icons.chat_bubble_outline_rounded,
    Icons.layers_outlined,
    Icons.sell_outlined,
  ];
  static const List<IconData> primaryActive = [
    Icons.space_dashboard_rounded,
    Icons.chat_bubble_rounded,
    Icons.layers_rounded,
    Icons.sell_rounded,
  ];
  static const List<int> primaryTabs = [0, 1, 2, 5];

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.bgElevated,
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: [
              for (var i = 0; i < primaryTabs.length; i++)
                Expanded(
                  child: _BottomItem(
                    label: primaryLabels[i],
                    icon: primaryIcons[i],
                    activeIcon: primaryActive[i],
                    selected: current == primaryTabs[i],
                    onTap: () => WebNavIntent.go(primaryTabs[i]),
                  ),
                ),
              const SizedBox(width: 2),
              Expanded(
                child: _BottomItem(
                  label: 'More',
                  icon: Icons.more_horiz_rounded,
                  activeIcon: Icons.more_horiz_rounded,
                  selected: current == 3 ||
                      current == 4 ||
                      current == 6 ||
                      current == WebNavIntent.editorTab,
                  onTap: () => _openMore(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openMore(BuildContext context) {
    final t = WebTokens.of(context);
    final settings = Get.isRegistered<SettingsController>()
        ? Get.find<SettingsController>()
        : null;

    Widget tabRow(BuildContext ctx, int index) => _MoreRow(
          icon: _WebShellState.icons[index],
          label: _WebShellState.labels[index],
          onTap: () {
            Navigator.pop(ctx);
            WebNavIntent.go(index);
          },
        );

    Widget legacyRow(BuildContext ctx, IconData icon, String label, String route) =>
        _MoreRow(
          icon: icon,
          label: label,
          onTap: () {
            Navigator.pop(ctx);
            onLegacy(route);
          },
        );

    showWebModal<void>(
      context: context,
      title: 'More',
      subtitle: 'Every web destination in one place.',
      maxWidth: 440,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('WORKSPACE', style: t.tiny),
          ),
          for (final i in [0, 1, 2, 3, 4, 5, 6]) tabRow(ctx, i),
          if (editorVisible)
            _MoreRow(
              icon: Icons.code_rounded,
              label: 'Editor',
              onTap: () {
                Navigator.pop(ctx);
                WebNavIntent.go(WebNavIntent.editorTab);
              },
            ),
          Divider(height: 1, color: t.border),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Text('BUILT-IN', style: t.tiny),
          ),
          _MoreRow(
            icon: Icons.history_rounded,
            label: 'Chat history',
            onTap: () {
              Navigator.pop(ctx);
              onHistory();
            },
          ),
          legacyRow(ctx, Icons.person_outline_rounded, 'Portfolio', AppRoutes.portfolio),
          legacyRow(ctx, Icons.article_outlined, 'Logs', AppRoutes.log),
          // Subscribe: langsung ke tab Pricing (view ter-sync) — route
          // legacy PlansView tidak dibuka di web.
          _MoreRow(
            icon: Icons.sell_outlined,
            label: 'Subscribe',
            onTap: () {
              Navigator.pop(ctx);
              WebNavIntent.go(5);
            },
          ),
          Divider(height: 1, color: t.border),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'PiercingBlow AI Platform'
              '${settings != null && settings.appVersion.value.isNotEmpty ? ' · v${settings.appVersion.value}' : ''}',
              style: t.tiny,
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreRow extends StatelessWidget {
  const _MoreRow({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: t.textMuted, size: 20),
      title: Text(label, style: t.body),
      trailing: Icon(Icons.chevron_right_rounded, size: 18, color: t.textFaint),
      onTap: onTap,
    );
  }
}

class _BottomItem extends StatelessWidget {
  const _BottomItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(selected ? activeIcon : icon,
                size: 21, color: selected ? t.accentText : t.textMuted),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? t.accentText : t.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Satu entri navigasi web. Dipakai supaya tab Editor bisa disisipkan dinamis
/// tanpa mengubah daftar label/ikon dasar.
class _NavEntry {
  const _NavEntry({
    required this.tab,
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.group,
  });

  final int tab;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String group;
}
