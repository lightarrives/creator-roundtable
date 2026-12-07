import 'package:bot_toast/bot_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:zhiban_ui/zhiban_ui.dart';

import '../pages/creator_roundtable/creator_roundtable_page.dart';
import '../pages/creator_roundtable/creator_roundtable_style.dart';
import '../pages/model_service/model_service_page.dart';
import '../routes/route_paths.dart';
import '../window/windows_window_controls.dart';

class RoundtableApp extends StatefulWidget {
  const RoundtableApp({super.key});

  @override
  State<RoundtableApp> createState() => _RoundtableAppState();
}

class _RoundtableAppState extends State<RoundtableApp> {
  late final GoRouter _router = GoRouter(
    initialLocation: RoutePaths.roundtable,
    routes: [
      GoRoute(
        path: RoutePaths.roundtable,
        pageBuilder: (context, state) => NoTransitionPage(
          child: Scaffold(
            backgroundColor: RoundtablePalette.canvas,
            body: Column(
              children: [
                if (PlatformUtils.isWindows)
                  const WindowsTitleBar(
                    backgroundColor: RoundtablePalette.canvas,
                  ),
                const Expanded(
                  child: SafeArea(
                    minimum: EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: CreatorRoundtablePage(
                      compactHeader: true,
                      initialCreatorListExpanded: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        routes: [
          GoRoute(
            path: RoutePaths.modelService.substring(1),
            pageBuilder: (context, state) => const NoTransitionPage(
              child: _RoundtableWorkspaceFrame(
                child: ModelServicePage(roundtableOnly: true),
              ),
            ),
          ),
        ],
      ),
    ],
  );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final botToastBuilder = BotToastInit();
    return MaterialApp.router(
      title: '博主蒸馏',
      debugShowCheckedModeBanner: false,
      theme: applyRoundtableTheme(AppTheme.light()),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.light,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
      builder: (context, child) => botToastBuilder(
        context,
        AppTheme.cupertinoThemeBuilder(
            context, child ?? const SizedBox.shrink()),
      ),
    );
  }
}

class _RoundtableWorkspaceFrame extends StatelessWidget {
  const _RoundtableWorkspaceFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        body: SafeArea(
          minimum: EdgeInsets.only(top: PlatformUtils.isMacOS ? 32 : 0),
          child: child,
        ),
      );
}
