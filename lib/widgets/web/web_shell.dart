import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../controllers/home_controller.dart';
import '../../core/web_style.dart';
import '../../services/discord_service.dart';
import '../../views/chat_view.dart';
import '../../views/web/web_api_view.dart';
import '../../views/web/web_dashboard_view.dart';
import '../../views/web/web_models_view.dart';
import '../../views/web/web_pricing_view.dart';
import '../../views/web/web_settings_view.dart';
import '../../views/web/web_usage_view.dart';
import '../chat_drawer.dart';
import '../web/web_ui.dart';

/// Responsif web shell: sidebar di desktop, icon rail di tablet, bottom bar
/// di mobile. Tujuh tab: Dashboard, Chat, Models, API, Usage, Pricing,
/// Settings.
///
/// Index tab di sini: 0 Dashboard, 1 Chat, 2 Models, 3 API, 4 Usage,
/// 5 Pricing, 6 Settings.
class WebShell extends StatefulWidget {
  const WebShell({super.key});

  @override
  State<WebShell> createState() => _WebShellState();
}

class _WebShellState extends State<WebShell> {
  int _tab = 0;

  static const List<String> _tabLabels = [
    'Dashboard',
    'Chat',
    'Models',
    'API',
    'Usage',
    'Pricing',
    'Settings',
  ];

  static const List<IconData> _tabIcons = [
    Icons.space_dashboard_outlined,
    Icons.chat_bubble_outline_rounded,
    Icons.layers_outlined,
    Icons.terminal_outlined,
    Icons.insights_outlined,
    Icons.sell_rounded,
    Icons.settings_outlined,
  ];

  static const List<IconData> _tabActiveIcons = [
    Icons.space_dashboard_rounded,
    Icons.chat_bubble_rounded,
    Icons.layers_rounded,
    Icons.terminal_rounded,
    Icons.insights_rounded,
    Icons.sell_rounded,
    Icons.settings_rounded,
  ];

  /// Index tab lama (HomeController) untuk sinkronisasi dengan kode lain
  /// yang memanggil `HomeController.changeTab`.
  static int? _oldTabIndex(int tab) {
    switch (tab) {
      case 1: // Chat
        return HomeController.chatTab;
      case 2: // Models
        return HomeController.modelsTab;
      case 5: // Pricing
        return HomeController.plansTab;
      case 6: // Settings
        return HomeController.settingsTab;
      default:
        return null;
    }
  }

  void _select(int index) {
    setState(() {
      _tab = index;
    });
    final old = _oldTabIndex(index);
    if (old != null) {
      Get.find<HomeController>().changeTab(old);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    final content = IndexedStack(
      index: _tab,
      children: const [
        WebDashboardView(),
        ChatView(),
        WebModelsView(),
        WebApiView(),
        WebUsageView(),
        WebPricingView(),
        WebSettingsView(),
      ],
    );
    return Scaffold(
      backgroundColor: t.bg,
      drawer: const ChatDrawer(),
      drawerScrimColor: t.bg.withValues(alpha: t.isDark ? 0.7 : 0.35),
      drawerEnableOpenDragGesture: _tab == 1,
      drawerEdgeDragWidth: 24,
      body: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        if (width >= WebBreakpoints.desktop) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SideNav(current: _tab, selected: _select),
              VerticalDivider(width: 1, thickness: 1, color: t.border),
              Expanded(child: content),
            ],
          );
        }
        if (width >= WebBreakpoints.tablet) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SideNav(current: _tab, selected: _select, rail: true),
              VerticalDivider(width: 1, thickness: 1, color: t.border),
              Expanded(child: content),
            ],
          );
        }
        return Column(
          children: [
            Expanded(child: content),
            _BottomNav(current: _tab, selected: _select),
          ],
        );
      }),
    );
  }
}

class _SideNav extends StatelessWidget {
  const _SideNav({
    required this.current,
    required this.selected,
    this.rail = false,
  });

  final int current;
  final void Function(int) selected;
  final bool rail;

  static const List<String> _groupLabels = ['Workspace', 'Platform', ''];

  @override
  Widget build(BuildContext context) {
    final t = WebTokens.of(context);
    return Container(
      width: rail ? 78 : 236,
      color: t.bgElevated,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                rail ? 0 : WebSpace.lg,
                rail ? 0 : WebSpace.xl,
                rail ? 0 : WebSpace.lg,
                WebSpace.lg),
            child: rail
                ? const Center(child: _LogoMark(size: 34))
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
                    ],
                  ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.symmetric(horizontal: rail ? 10 : 12),
              children: [
                for (var i = 0; i < _WebShellState._tabLabels.length; i++) ...[
                  if (!rail &&
                      i > 0 &&
                      _groupLabels[i] != _groupLabels[i - 1] &&
                      _groupLabels[i].isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 8),
                      child: Text(_groupLabels[i].toUpperCase(), style: t.tiny),
                    ),
                  _NavButton(
                    label: _WebShellState._tabLabels[i],
                    icon: _WebShellState._tabIcons[i],
                    activeIcon: _WebShellState._tabActiveIcons[i],
                    selected: current == i,
                    onTap: () => selected(i),
                    rail: rail,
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
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
  final bool selected;
  final VoidCallback onTap;
  final bool rail;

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
    return Obx(() {
      final user = ds.sessionUser.value;
      final account = ds.sessionAccount.value;
      final tier = (ds.sessionTier.value.isNotEmpty
              ? ds.sessionTier.value
              : (account?.tier ?? 'free'))
          .toUpperCase();
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: WebRadius.card,
          border: Border.all(color: t.border),
        ),
        child: Row(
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
                (user?.username.isNotEmpty == true
                        ? user!.username.substring(0, 1)
                        : 'G')
                    .toUpperCase(),
                style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.accentText),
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
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: t.tiny),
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
                onPressed: () =>
                    Get.find<HomeController>().changeTab(HomeController.settingsTab),
              ),
          ],
        ),
      );
    });
  }
}

class _BottomNav extends StatelessWidget {
  const _BottomNav({
    required this.current,
    required this.selected,
  });

  final int current;
  final void Function(int) selected;

  static const List<String> _primaryLabels = ['Dashboard', 'Chat', 'Models', 'Pricing'];

  static const List<IconData> _primaryIcons = [
    Icons.space_dashboard_outlined,
    Icons.chat_bubble_outline_rounded,
    Icons.layers_outlined,
    Icons.sell_rounded,
  ];

  static const List<IconData> _primaryActiveIcons = [
    Icons.space_dashboard_rounded,
    Icons.chat_bubble_rounded,
    Icons.layers_rounded,
    Icons.sell_rounded,
  ];

  static const List<int> _primaryIndices = [0, 1, 2, 5];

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
              for (var i = 0; i < _primaryIndices.length; i++)
                Expanded(
                  child: _BottomItem(
                    label: _primaryLabels[i],
                    icon: _primaryIcons[i],
                    activeIcon: _primaryActiveIcons[i],
                    selected: current == _primaryIndices[i],
                    onTap: () => selected(_primaryIndices[i]),
                  ),
                ),
              const SizedBox(width: 2),
              Expanded(
                child: _BottomItem(
                  label: 'More',
                  icon: Icons.more_horiz_rounded,
                  activeIcon: Icons.more_horiz_rounded,
                  selected: current == 3 || current == 4 || current == 6,
                  onTap: () => selected(3),
                ),
              ),
            ],
          ),
        ),
      ),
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
