import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'core/desktop_autostart.dart' if (dart.library.html) 'core/io_stub.dart';
import 'package:hive_flutter/hive_flutter.dart';
// import 'firebase_options.dart';
import 'controllers/settings_controller.dart';
import 'controllers/cloud_model_controller.dart';
import 'controllers/code_workspace_controller.dart';
import 'controllers/model_controller.dart';
import 'core/theme.dart';
import 'core/app_translations.dart';
//////
import 'core/routes.dart';
import 'services/hive_service.dart';
import 'services/discord_service.dart';
import 'services/secure_key_store.dart';
import 'services/inference_service.dart';
import 'services/cloud_service.dart';
import 'services/workspace_service.dart';
import 'services/dashboard_config_service.dart';
import 'services/plans_service.dart';
import 'services/web_search_service.dart';
import 'services/web_update_service.dart';
import 'services/download_service.dart';
import 'services/update_service.dart';
import 'services/device_info_service.dart';
import 'services/device_report_service.dart';
import 'services/local_image_service.dart';
import 'services/app_log_service.dart';
import 'services/crash_reporting_service.dart';
import 'services/image_generation_notification_service.dart';
import 'services/portfolio_notification_service.dart';
import 'core/constants.dart';
import 'core/desktop_login_code.dart';

/// True kalau user sedang membuka endpoint callback OAuth Discord
/// (https://piercingblow.ai.id/auth/discord).
bool get isDiscordCallbackRoute {
  if (!kIsWeb) return false;
  return Uri.base.path.endsWith(AppRoutes.authDiscord);
}

bool get isDesktopLoginRoute {
  if (!kIsWeb) return false;
  final u = Uri.base;
  return u.path.endsWith(AppRoutes.desktopLogin) ||
      u.fragment.endsWith(AppRoutes.desktopLogin);
}

Map<String, String> _webQueryParameters() {
  final u = Uri.base;
  if (u.queryParameters.isNotEmpty) return u.queryParameters;
  final parts = u.fragment.split('?');
  if (parts.length < 2) return const <String, String>{};
  return Uri.splitQueryString(parts.sublist(1).join('?'));
}

/// Rute awal aplikasi: halaman callback OAuth / login desktop kalau memang
/// dibuka dari link, selain itu home. Hash route (mis. `#/portfolio`) juga
/// dihormati supaya refresh tidak kembali ke home dan tombol back tidak buntu.
String _initialRoute() {
  if (isDiscordCallbackRoute) return AppRoutes.authDiscord;
  if (isDesktopLoginRoute) return AppRoutes.desktopLogin;
  if (kIsWeb) {
    final fragment = Uri.base.fragment.replaceFirst(RegExp(r'^#?'), '');
    const routes = [
      AppRoutes.portfolio,
      AppRoutes.chat,
      AppRoutes.task,
      AppRoutes.log,
      AppRoutes.cluster,
      AppRoutes.plans,
    ];
    for (final route in routes) {
      if (fragment == route ||
          fragment.startsWith('$route?') ||
          fragment.startsWith('$route/')) {
        return route;
      }
    }
  }
  return AppRoutes.home;
}

void main() {
  if (kIsWeb && isDesktopLoginRoute) {
    initialDesktopLoginCode = _webQueryParameters()['code'] ?? '';
  }
  final appLogBuffer = <String>[];

  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();

    // Register logger first so everything routes to it
    final appLog = AppLogService();
    Get.put(appLog);

    // ErrorWidget builder — kalau ada widget crash, tampilkan kotak error
    // (bukan seluruh halaman blank) + detail dicatat ke log aplikasi.
    ErrorWidget.builder = (FlutterErrorDetails details) {
      // ignore: avoid_print
      print('[widget-error] ${details.exceptionAsString()}');
      appLog.error(
        'Render error: ${details.exceptionAsString()}',
        details: details.exception,
      );
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Sebuah widget gagal ditampilkan. Coba reload halaman.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15),
          ),
        ),
      );
    };
    FlutterError.onError = (details) {
      // ignore: avoid_print
      print('[flutter-error] ${details.exceptionAsString()}');
      appLog.error(
        'Flutter error: ${details.exceptionAsString()}',
        details: details.exception,
      );
      FlutterError.presentError(details);
    };

    // Flush buffered prints
    for (final line in appLogBuffer) {
      appLog.info(line);
    }
    appLogBuffer.clear();

    appLog.info('App started');

    // Initialize Firebase before any Firebase-dependent services
    try {
      // await Firebase.initializeApp(
      //   options: DefaultFirebaseOptions.currentPlatform,
      // );
    } catch (e) {
      appLog.error('[Firebase] Initialization failed', details: e);
    }

    // Support phones and tablets in portrait or landscape.
    if (!kIsWeb) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    }

    // Initialize Hive
    await Hive.initFlutter();

    // Register global services
    await Get.putAsync(() => HiveService().init().timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            appLog.error('HiveService.init timed out');
            return HiveService();
          },
        ));
    // Keys are loaded before SettingsController so the rest of the app can
    // read them synchronously.
    await Get.putAsync(() => SecureKeyStore().init().timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            appLog.error('SecureKeyStore.init timed out');
            return SecureKeyStore();
          },
        ));
    await Get.putAsync(() => DeviceInfoService().init().timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            appLog.error('DeviceInfoService.init timed out');
            return DeviceInfoService();
          },
        ));

    // Settings controller must be initialized before runApp for theme support
    final settingsController = Get.put(SettingsController());
    Get.put(CloudModelController());
    Get.put(DiscordService(), permanent: true);

    Get.put(InferenceService()); // Auto-start the AI server on desktop.
    Get.put(WebSearchService(), permanent: true);
    if (!kIsWeb) {
      autoStartDesktopAI();
    }
    Get.put(CloudService());
    Get.put(DownloadService());
    // Workspace/Code: hanya aktif di desktop (stub aman di web).
    Get.put(WorkspaceService());
    // Editor HTML/CSS/JS web: state proyek disimpan di Hive.
    Get.put(CodeWorkspaceController());
    // Config dari dashboard admin (server, model, alamat AI server).
    Get.put(DashboardConfigService(), permanent: true).ensureLoaded();
    // Muat paket sekali di awal supaya badge "SALE" di nav Subscribe tahu
    // ada Limited Sale aktif tanpa perlu membuka tab Subscribe dulu.
    final plansService = Get.put(PlansService(), permanent: true);
    plansService.fetchPlans(); // sengaja tidak di-await; hasil ke flag Rx
    // Web: muat ulang otomatis kalau ada bundle baru di server.
    Get.put(WebUpdateService(), permanent: true)..start();

    // Web: default to the dedicated Local AI provider (listed above
    // OpenRouter) so users don't need a cloud API key. Also migrates the
    // legacy setup that stored Local AI inside the Custom API provider.
    if (kIsWeb) {
      final settings = Get.find<SettingsController>();
      final hive = Get.find<HiveService>();
      final savedProvider =
          hive.getSetting<String>(AppConstants.keyCloudProvider) ?? '';
      final profileIndex = settings.customCloudProfileIndex.value;
      final activeProfile = profileIndex >= 0 &&
              profileIndex < settings.customCloudProfiles.length
          ? settings.customCloudProfiles[profileIndex]
          : null;
      final isLegacyLocalCustom = savedProvider == 'custom' &&
          settings.customCloudName.value == 'Local AI' &&
          ((activeProfile?['baseUrl'] ?? settings.customCloudBaseUrl.value) ==
              settings.localServerUrl.value);
      if (savedProvider.isEmpty || isLegacyLocalCustom) {
        await settings.setCloudProvider('local');
        await settings.setInferenceMode('cloud');
        if (isLegacyLocalCustom) {
          // Drop the surplus "Local AI" entry from the Custom API list.
          await settings.clearCustomCloudConfig();
        }
      }
    }

    // Discord (DS) OAuth: config comes from the private admin dashboard's
    // backend. Restore the session, refresh role/tier, and on web handle an
    // OAuth redirect (`?code=`) through the server-side exchange.
    //
    // Kegagalan jaringan tidak boleh menggagalkan startup sebelum runApp
    // (window tidak akan pernah tampil). Di desktop proses ini berjalan di
    // belakang supaya window langsung muncul; di web tetap ditunggu karena
    // callback OAuth harus selesai sebelum UI dirender.
    Future<void> syncDiscordSession() async {
      try {
        final discord = Get.find<DiscordService>();
        final serverConfig = await discord.loadServerConfig();
        if (serverConfig != null) {
          final settings = Get.find<SettingsController>();
          final aiServerUrl = (serverConfig['aiServerUrl'] ?? '').toString();
          final hive = Get.find<HiveService>();
          final savedLocalUrl =
              hive.getSetting<String>(AppConstants.keyLocalServerUrl) ?? '';
          final localUrlUnset = savedLocalUrl.isEmpty ||
              savedLocalUrl == AppConstants.defaultLocalServerUrl;
          if (aiServerUrl.isNotEmpty && localUrlUnset) {
            await settings.setLocalServerUrl(
              DashboardConfigService.normalizeAiBase(aiServerUrl),
            );
          }
          // Secret AI server tidak pernah dikirim ke user anymore: aplikasi
          // memakai API key milik user lewat gateway (Settings → AI API key).
        }
        await discord.loadSessionAndAccess();
        if (kIsWeb && !isDiscordCallbackRoute) {
          final discordUser = await discord.tryHandleRedirect();
          if (discordUser != null) {
            appLog.info(
                'Discord login OK: ${discordUser.id} @${discordUser.username}');
          }
        }
      } catch (e, stack) {
        appLog.error('[Discord] Startup sync failed', details: '$e\n$stack');
      }
    }

    if (Get.isRegistered<DiscordService>()) {
      final sync = syncDiscordSession();
      if (kIsWeb) {
        await sync;
      } else {
        unawaited(sync);
      }
    }
    // Log perangkat + IP ke dashboard admin (background, tidak menahan UI).
    final deviceReport = Get.put(DeviceReportService(), permanent: true);
    unawaited(deviceReport.report());
    if (Get.isRegistered<DiscordService>()) {
      ever(Get.find<DiscordService>().sessionUser, (_) {
        unawaited(deviceReport.report(force: true));
      });
    }
    if (UpdateService.isSupported) Get.put(UpdateService(), permanent: true);
    Get.put(LocalImageService());
    final crashReporting =
        await Get.putAsync(() => CrashReportingService().init().timeout(
              const Duration(seconds: 10),
              onTimeout: () {
                appLog.error('CrashReportingService.init timed out');
                return CrashReportingService();
              },
            ));
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      print('[main] FlutterError: ${details.exceptionAsString()}\n'
          '${details.stack}');
      appLog.error(
        details.exceptionAsString(),
        details: details.stack?.toString() ?? 'No stack',
      );
      crashReporting.recordFlutterFatal(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      print('[main] PlatformDispatcher error: $error\n$stack');
      appLog.error(
        error.toString(),
        details: stack.toString(),
      );
      crashReporting.recordFatal(error, stack, reason: 'platform_dispatcher');
      return true;
    };
    final imageNotifications = Get.put(ImageGenerationNotificationService());
    try {
      await imageNotifications.init().timeout(const Duration(seconds: 3));
      await imageNotifications
          .configureBackgroundService()
          .timeout(const Duration(seconds: 3));
    } catch (e) {
      appLog.error('[Notifications] Init failed', details: e);
    }
    appLog.info('Notifications initialized');
    // Portofolio: notifikasi in-app tiap 5 jam (auto-close 5 detik).
    Get.put(PortfolioNotificationService());
    Get.put(ModelController());
    appLog.info('All services initialized, launching app');

    // Auto-configure inference settings based on device RAM
    _autoConfigureForDevice();

    // Keep last model as a quick-load option, but do not auto-load on startup.
    _validateLastModel();

    runApp(const PiercingBlowApp());

    // Apply system UI after frame is rendered so Get.mediaQuery is available
    WidgetsBinding.instance.addPostFrameCallback((_) {
      settingsController.setThemeMode(settingsController.themeMode.value);
    });
  }, (error, stack) async {
    print('[main] Uncaught zone error: $error\n$stack');
    if (Get.isRegistered<AppLogService>()) {
      Get.find<AppLogService>().error(
        'Uncaught zone error: $error',
        details: stack.toString(),
      );
    }
    if (Get.isRegistered<CrashReportingService>()) {
      await Get.find<CrashReportingService>()
          .recordFatal(error, stack, reason: 'run_zoned_guarded');
    }
  }, zoneSpecification: ZoneSpecification(
    print: (self, parent, zone, line) {
      if (Get.isRegistered<AppLogService>()) {
        Get.find<AppLogService>().info(line);
      } else {
        appLogBuffer.add(line);
      }
      parent.print(zone, line);
    },
  ));
}

/// Validates that remembered models still exist on disk.
/// Does NOT auto-load — the HomeView will ask the user on first launch.
void _validateLastModel() async {
  final hive = Get.find<HiveService>();
  final downloadService = Get.find<DownloadService>();

  // Validate last text/LLM model
  final textModelName = hive.getSetting<String>(AppConstants.keyLocalModelName);
  final textModelPath = hive.getSetting<String>(AppConstants.keyLocalModelPath);
  if (textModelName != null &&
      textModelName.isNotEmpty &&
      textModelPath != null &&
      textModelPath.isNotEmpty) {
    if (!await downloadService.isModelDownloaded(textModelName)) {
      await hive.setSetting(AppConstants.keyLocalModelPath, '');
      await hive.setSetting(AppConstants.keyLocalModelName, '');
    }
  }

  // Validate last image model
  final imageModelName =
      hive.getSetting<String>(AppConstants.keyImageModelName);
  final imageModelPath =
      hive.getSetting<String>(AppConstants.keyImageModelPath);
  if (imageModelName != null &&
      imageModelName.isNotEmpty &&
      imageModelPath != null &&
      imageModelPath.isNotEmpty) {
    if (!await downloadService.isModelDownloaded(imageModelName)) {
      await hive.setSetting(AppConstants.keyImageModelPath, '');
      await hive.setSetting(AppConstants.keyImageModelName, '');
    }
  }
}

/// Auto-set optimized inference params based on device RAM (only on first launch).
void _autoConfigureForDevice() {
  final hive = Get.find<HiveService>();
  final device = Get.find<DeviceInfoService>();

  // Only auto-configure if user hasn't already set values (first launch)
  final hasConfigured =
      hive.getSetting<bool>('device_auto_configured') ?? false;
  if (hasConfigured) return;

  hive.setSetting(AppConstants.keyContextSize, device.recommendedContextSize);
  hive.setSetting(AppConstants.keyMaxTokens, device.recommendedMaxTokens);
  hive.setSetting(AppConstants.keyTemperature, 0.3);
  hive.setSetting('device_auto_configured', true);

  Get.find<AppLogService>().info(
      '[AutoConfig] Set context=${device.recommendedContextSize}, '
      'maxTokens=${device.recommendedMaxTokens} for ${device.totalRamGB.value.toStringAsFixed(1)}GB RAM');
}

class PiercingBlowApp extends StatelessWidget {
  const PiercingBlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = Get.find<SettingsController>();
    return Obx(() {
      final themeMode = settings.themeMode.value;
      final scale = settings.fontScale.value; // read here → Obx tracks it
      return GetMaterialApp(
        title: 'PiercingBlow AI',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: themeMode,
        locale: const Locale('en', 'US'),
        fallbackLocale: const Locale('en', 'US'),
        translations: AppTranslations(),
        supportedLocales: const <Locale>[Locale('en', 'US')],
        initialRoute: _initialRoute(),
        getPages: AppPages.pages,
        // Slide halus ke halaman mana pun (portofolio termasuk).
        defaultTransition: Transition.rightToLeft,
        transitionDuration: const Duration(milliseconds: 350),
        builder: (ctx, child) => MediaQuery(
          data: MediaQuery.of(ctx).copyWith(
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
      );
    });
  }
}
