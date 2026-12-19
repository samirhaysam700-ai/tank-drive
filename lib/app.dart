import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/providers/app_providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

class TankDriveApp extends ConsumerStatefulWidget {
  const TankDriveApp({super.key});

  @override
  ConsumerState<TankDriveApp> createState() => _TankDriveAppState();
}

class _TankDriveAppState extends ConsumerState<TankDriveApp>
    with WidgetsBindingObserver {
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final lockOn = await ref.read(secureStoreProvider).readAppLockEnabled();
      if (!mounted || !lockOn) return;
      final currentLoc = appRouter.routerDelegate.currentConfiguration.uri.path;
      if (currentLoc != '/lock') {
        appRouter.push('/lock');
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final paused = _pausedAt;
      _pausedAt = null;
      final settings = ref.read(settingsProvider);
      if (!settings.appLockEnabled || paused == null) return;
      // Avoid locking right after brief system dialogs (e.g. biometric prompt itself)
      if (DateTime.now().difference(paused).inSeconds < 3) return;
      final currentLoc = appRouter.routerDelegate.currentConfiguration.uri.path;
      if (currentLoc != '/lock' &&
          currentLoc != '/onboarding' &&
          currentLoc != '/login') {
        appRouter.push('/lock');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'Tank Drive',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      locale: settings.locale,
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: appRouter,
    );
  }
}
