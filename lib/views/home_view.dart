import 'package:flutter/foundation.dart' show kIsWeb;
import '../widgets/web/web_shell.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import '../controllers/home_controller.dart';
import '../widgets/chat_drawer.dart';
import 'chat_view.dart';
import 'model_view.dart';
import 'plans_view.dart';
import 'settings_view.dart';
import 'workspace_view.dart';
import '../core/haptics.dart';
import '../core/ui.dart';
import '../services/plans_service.dart';
import '../widgets/sale_fx.dart';

class HomeView extends GetView<HomeController> {
  const HomeView({super.key});

  static const _tabs = [
    _NavItem(
        icon: Icons.chat_bubble_outline_rounded,
        activeIcon: Icons.chat_bubble_rounded,
        label: 'nav.chats'),
    if (!kIsWeb)
      _NavItem(
          icon: Icons.terminal_rounded,
          activeIcon: Icons.terminal_rounded,
          label: 'nav.code'),
    _NavItem(
        icon: Icons.layers_outlined,
        activeIcon: Icons.layers_rounded,
        label: 'nav.models'),
    _NavItem(
        icon: Icons.sell_outlined,
        activeIcon: Icons.sell_rounded,
        label: 'nav.subscribe'),
    _NavItem(
        icon: Icons.settings_outlined,
        activeIcon: Icons.settings,
        label: 'nav.settings'),
  ];

  bool get _isWide {
    // Force bottom navbar for all layouts per user request
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) return const WebShell();
    final t = AppTokens.of(context);
    final isDark = t.isDark;
    return Obx(() => Scaffold(
          key: controller.scaffoldKey,
          backgroundColor: t.bg,
          drawer: const ChatDrawer(),
          drawerScrimColor: t.bg.withValues(alpha: isDark ? 0.7 : 0.4),
          // Edge-swipe only where the sidebar makes sense.
          drawerEnableOpenDragGesture: controller.currentTab.value == 0,
          drawerEdgeDragWidth: 28,
          body: Obx(() {
            final content = IndexedStack(
              index: controller.currentTab.value,
              children: kIsWeb
                  ? const [
                      ChatView(),
                      ModelView(),
                      PlansView(),
                      SettingsView(),
                    ]
                  : const [
                      ChatView(),
                      WorkspaceView(),
                      ModelView(),
                      PlansView(),
                      SettingsView(),
                    ],
            );
            // Slide halus dari kanan setiap kali pindah tab, tapi IndexedStack
            // tetap menjaga state tiap halaman.
            final animated = _AnimatedTabContent(
              index: controller.currentTab.value,
              child: content,
            );
            if (_isWide) {
              return Row(children: [
                _buildSidebar(context, t),
                VerticalDivider(width: 0.5, thickness: 0.5, color: t.hairline),
                Expanded(child: animated),
              ]);
            }
            return animated;
          }),
          bottomNavigationBar: _isWide ? null : _buildBottomNav(context, t),
        ));
  }

  Widget _buildBottomNav(BuildContext context, AppTokens t) {
    final accent = t.accent;
    final muted = t.muted;
    final current = controller.currentTab.value;
    return Container(
      decoration: BoxDecoration(
        color: t.bg,
        border: Border(top: BorderSide(color: t.hairline, width: 0.5)),
        boxShadow: [
          BoxShadow(
              color: accent.withValues(alpha: t.isDark ? 0.06 : 0.03),
              blurRadius: 18,
              offset: const Offset(0, -4)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 54,
          child: Row(children: [
            for (var i = 0; i < _tabs.length; i++)
              Expanded(
                child: Semantics(
                  selected: current == i,
                  button: true,
                  label: _tabs[i].label.tr,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (current != i) Haptics.selectionClick();
                      controller.changeTab(i);
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Stack(
                          clipBehavior: Clip.none,
                          alignment: Alignment.center,
                          children: [
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              child: Icon(
                                current == i ? _tabs[i].activeIcon : _tabs[i].icon,
                                key: ValueKey(current == i),
                                size: 23,
                                color: current == i ? accent : muted,
                              ),
                            ),
                            // Badge SALE kuning keemasan — hanya muncul saat
                            // ada Limited Sale aktif di gateway.
                            if (_tabs[i].label == 'nav.subscribe')
                              Positioned(
                                top: -4,
                                right: -8,
                                child: Obx(() {
                                  final svc = Get.find<PlansService>();
                                  if (!svc.anySaleActive.value) {
                                    return const SizedBox.shrink();
                                  }
                                  return const SaleNavBadge();
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(_tabs[i].label.tr,
                            style: GoogleFonts.inter(
                                fontSize: 10.5,
                                letterSpacing: 0.1,
                                fontWeight: current == i
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: current == i ? accent : muted)),
                      ],
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _buildSidebar(BuildContext context, AppTokens t) {
    final accent = t.accent;
    final muted = t.muted;

    return Container(
      width: 76,
      color: t.bg,
      child: Column(children: [
        // const SizedBox(height: 20),
        // Image.asset(
        //   'assets/icons/appicon.png',
        //   width: 40,
        //   height: 40,
        // ),
        // const SizedBox(height: 20),
        Expanded(child: Obx(() {
          final current = controller.currentTab.value;
          return ListView.builder(
            primary: false,
            itemCount: _tabs.length,
            itemBuilder: (_, i) {
              final tab = _tabs[i];
              final sel = current == i;
              return Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                child: Material(
                  color:
                      sel ? accent.withValues(alpha: 0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => controller.changeTab(i),
                    child: SizedBox(
                      height: 52,
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(sel ? tab.activeIcon : tab.icon,
                                color: sel ? accent : muted, size: 20),
                            const SizedBox(height: 3),
                            Text(tab.label,
                                style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight:
                                        sel ? FontWeight.w600 : FontWeight.w400,
                                    color: sel ? accent : muted)),
                          ]),
                    ),
                  ),
                ),
              );
            },
          );
        })),
        const SizedBox(height: 16),
      ]),
    );
  }
}

class _NavItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const _NavItem(
      {required this.icon, required this.activeIcon, required this.label});
}

/// Slide masuk dari kanan saat index tab berubah, tanpa mengganti child
/// (state tiap halaman tetap terjaga oleh IndexedStack).
class _AnimatedTabContent extends StatefulWidget {
  final int index;
  final Widget child;
  const _AnimatedTabContent({required this.index, required this.child});

  @override
  State<_AnimatedTabContent> createState() => _AnimatedTabContentState();
}

class _AnimatedTabContentState extends State<_AnimatedTabContent>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0.28, 0),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  ));

  @override
  void initState() {
    super.initState();
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant _AnimatedTabContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SlideTransition(position: _slide, child: widget.child);
}
