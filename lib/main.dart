import 'dart:async';

import 'package:feedback/feedback.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_ship_app/app_routes.dart';
import 'package:flutter_ship_app/env/env.dart';
import 'package:flutter_ship_app/env/flavor.dart';
import 'package:flutter_ship_app/src/app_startup.dart';
import 'package:flutter_ship_app/src/common_widgets/show_alert_dialog.dart';
import 'package:flutter_ship_app/src/domain/app.dart';
import 'package:flutter_ship_app/src/domain/epic.dart';
import 'package:flutter_ship_app/src/monitoring/analytics_facade.dart';
import 'package:flutter_ship_app/src/monitoring/error_logger.dart';
import 'package:flutter_ship_app/src/monitoring/logger_navigator_observer.dart';
import 'package:flutter_ship_app/src/monitoring/mixpanel_analytics_client.dart';
import 'package:flutter_ship_app/src/presentation/create_edit_app_screen.dart';
import 'package:flutter_ship_app/src/presentation/epics_checklist_screen.dart';
import 'package:flutter_ship_app/src/presentation/settings_screen.dart';
import 'package:flutter_ship_app/src/presentation/tasks_checklist_screen.dart';
import 'package:flutter_ship_app/src/utils/canvas_kit/is_canvas_kit.dart';
import 'package:flutter_ship_app/src/utils/shared_preferences_provider.dart';
import 'package:flutter_ship_app/src/presentation/apps_list_screen.dart';
import 'package:flutter_ship_app/src/utils/app_theme_data.dart';
import 'package:flutter_ship_app/src/utils/app_theme_mode.dart';
import 'package:flutter_ship_app/src/utils/string_hardcoded.dart';
import 'package:flutter_ship_app/src/utils/url_launcher_provider.dart';
import 'package:force_update_helper/force_update_helper.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> runMainApp() async {
  SentryWidgetsFlutterBinding.ensureInitialized();
  await SentryFlutter.init((options) {
    options.dsn = Env.sentryDsn;
    options.environment = getFlavor().name;
    options.tracesSampleRate = 1.0;
    options.profilesSampleRate = 1.0;
  });
  final container = ProviderContainer();
  await container.read(sharedPreferencesProvider.future);
  // * Preload MixpanelAnalyticsClient, so we can make unawaited analytics calls
  await container.read(mixpanelAnalyticsClientProvider.future);
  final analytics = container.read(analyticsFacadeProvider);
  unawaited(analytics.trackAppOpened());
  runApp(UncontrolledProviderScope(
    container: container,
    child: !kIsWeb || isCanvasKitRenderer()
        ? AppStartupWidget(
            onLoaded: (context) => BetterFeedback(child: MainApp()))
        : const MainApp(),
  ));
}

final _rootNavigatorKey = GlobalKey<NavigatorState>();

class MainApp extends ConsumerWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // throw Exception('iVisa ${getFlavor().name}');
    final themeMode = ref.watch(appThemeModeNotifierProvider);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppThemeData.light(),
      darkTheme: AppThemeData.dark(),
      themeMode: themeMode,
      navigatorKey: _rootNavigatorKey,
      builder: (context, child) {
        return AppStartupWidget(
          onLoaded: (_) => ForceUpdateWidget(
            navigatorKey: _rootNavigatorKey,
            forceUpdateClient: ForceUpdateClient(
              // We could fetch this from a gist or our own server or Firebase
              fetchRequiredVersion: () => Future.value('0.3.4'),
              iosAppStoreId: Env.appStoreId,
            ),
            allowCancel: false,
            showForceUpdateAlert: (context, allowCancel) => showAlertDialog(
              context: context,
              title: 'App Update Required'.hardcoded,
              content: 'Please update to continue using the app.',
              cancelActionText: allowCancel ? 'Later'.hardcoded : null,
              defaultActionText: 'Update Now'.hardcoded,
            ),
            showStoreListing: (storeUrl) async {
              ref.read(urlLauncherProvider).launch(
                    Uri.parse(
                        'https://www.apple.com/us/search/ivisa?src=globalnav'),
                    mode: LaunchMode.externalApplication,
                  );
            },
            onException: (e, st) {
              ref.read(errorLoggerProvider).logException(e, st);
            },
            child: AppStartupLoadedWidget(
              child: child!,
            ),
          ),
        );
      },
      navigatorObservers: [
        SentryNavigatorObserver(),
        LoggerNavigatorObserver(ref.read(analyticsFacadeProvider))
      ],
      onGenerateRoute: (settings) {
        return switch (settings.name) {
          AppRoutes.apps => MaterialPageRoute(
              settings: settings,
              builder: (_) => const AppsListScreen(),
            ),
          AppRoutes.createApp => MaterialPageRoute(
              settings: settings,
              fullscreenDialog: true,
              builder: (_) {
                return const CreateOrEditAppScreen();
              },
            ),
          AppRoutes.editApp => MaterialPageRoute(
              settings: settings,
              fullscreenDialog: true,
              builder: (_) {
                final app = settings.arguments as App;
                return CreateOrEditAppScreen(app: app);
              },
            ),
          AppRoutes.epics => MaterialPageRoute(
              settings: settings,
              builder: (_) {
                final app = settings.arguments as App;
                return EpicsChecklistScreen(app: app);
              },
            ),
          AppRoutes.tasks => MaterialPageRoute(
              settings: settings,
              builder: (_) {
                final args = settings.arguments as ({App app, Epic epic});
                return TasksChecklistScreen(app: args.app, epic: args.epic);
              },
            ),
          AppRoutes.settings => MaterialPageRoute(
              settings: settings,
              fullscreenDialog: true,
              builder: (_) => const SettingsScreen(),
            ),
          _ =>
            throw UnimplementedError('Route named ${settings.name} not found'),
        };
      },
      initialRoute: AppRoutes.apps,
    );
  }
}

// ignore_for_file:avoid-undisposed-instances,avoid-nullable-interpolation
