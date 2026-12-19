import 'package:go_router/go_router.dart';
import '../../ui/screens/boot_screen.dart';
import '../../ui/screens/favorites_screen.dart';
import '../../ui/screens/file_preview_screen.dart';
import '../../ui/screens/folder_browser_screen.dart';
import '../../ui/screens/login_screen.dart';
import '../../ui/screens/main_shell_screen.dart';
import '../../ui/screens/onboarding_screen.dart';
import '../../ui/screens/search_screen.dart';
import '../../ui/screens/settings_screen.dart';
import '../../ui/screens/splash_lock_screen.dart';
import '../../ui/screens/trash_screen.dart';

final appRouter = GoRouter(
  initialLocation: '/boot',
  routes: [
    GoRoute(
      path: '/boot',
      builder: (_, __) => const BootScreen(),
    ),
    GoRoute(
      path: '/lock',
      builder: (_, __) => const SplashLockScreen(),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (_, __) => const OnboardingScreen(),
    ),
    GoRoute(
      path: '/login',
      builder: (_, __) => const LoginScreen(),
    ),
    GoRoute(
      path: '/home',
      builder: (_, __) => const MainShellScreen(),
    ),
    GoRoute(
      path: '/folder/:topicId',
      builder: (_, state) => FolderBrowserScreen(
        topicId: int.tryParse(state.pathParameters['topicId'] ?? ''),
      ),
    ),
    GoRoute(
      path: '/search',
      builder: (_, __) => const SearchScreen(),
    ),
    GoRoute(
      path: '/favorites',
      builder: (_, __) => const FavoritesScreen(),
    ),
    GoRoute(
      path: '/trash',
      builder: (_, __) => const TrashScreen(),
    ),
    GoRoute(
      path: '/preview/:fileId',
      builder: (_, state) => FilePreviewScreen(
        fileId: state.pathParameters['fileId'] ?? '',
      ),
    ),
    GoRoute(
      path: '/settings',
      builder: (_, __) => const SettingsScreen(),
    ),
  ],
);
