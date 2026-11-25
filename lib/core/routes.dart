import 'package:get/get.dart';
import '../controllers/home_controller.dart';
import '../controllers/chat_controller.dart';
import '../controllers/task_controller.dart';
import '../controllers/model_controller.dart';
import '../controllers/settings_controller.dart';
import '../controllers/workspace_controller.dart';
import '../views/home_view.dart';
import '../views/chat_view.dart';
import '../views/task_view.dart';
import '../views/discord_callback_view.dart';
import '../views/desktop_login_view.dart';
import '../views/portfolio_view.dart';
import '../views/log_view.dart';
import '../views/cluster_view.dart';
import '../views/plans_view.dart';

abstract class AppRoutes {
  static const home = '/';
  static const chat = '/chat';
  static const task = '/task';

  /// Endpoint callback OAuth Discord — didaftarkan di Discord Developer
  /// Portal → Redirects (https://piercingblow.ai.id/auth/discord).
  static const authDiscord = '/auth/discord';

  /// Halaman persetujuan login desktop, dipanggil Orca.
  static const desktopLogin = '/desktop-login';

  /// Portofolio cyberpunk (notifikasi 5 jam & Pengaturan → About).
  static const portfolio = '/portfolio';

  /// Sub-halaman Pengaturan & paket (hash route supaya refresh/back jalan).
  static const log = '/log';
  static const cluster = '/cluster';
  static const plans = '/plans';
}

class AppPages {
  static final pages = [
    GetPage(
      name: AppRoutes.home,
      page: () => const HomeView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => HomeController());
        Get.lazyPut(() => ChatController());
        Get.lazyPut(() => TaskController());
        Get.lazyPut(() => ModelController());
        Get.lazyPut(() => SettingsController());
        Get.lazyPut(() => WorkspaceController());
      }),
    ),
    GetPage(
      name: AppRoutes.authDiscord,
      page: () => const DiscordCallbackView(),
    ),
    GetPage(
      name: AppRoutes.desktopLogin,
      page: () => const DesktopLoginView(),
    ),
    GetPage(
      name: AppRoutes.chat,
      page: () => const ChatView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => ChatController());
      }),
    ),
    GetPage(
      name: AppRoutes.task,
      page: () => const TaskView(),
      binding: BindingsBuilder(() {
        Get.lazyPut(() => TaskController());
      }),
    ),
    GetPage(
      name: AppRoutes.portfolio,
      page: () => const PortfolioView(),
    ),
    GetPage(
      name: AppRoutes.log,
      page: () => const LogView(),
    ),
    GetPage(
      name: AppRoutes.cluster,
      page: () => const ClusterView(),
    ),
    GetPage(
      name: AppRoutes.plans,
      page: () => const PlansView(),
    ),
  ];
}