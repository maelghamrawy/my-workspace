import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/name_setup_screen.dart';
import '../../features/auth/presentation/providers/auth_controller.dart';
import '../../features/auth/presentation/providers/auth_state.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/invites/join_invite_screen.dart';
import '../../features/onboarding/presentation/onboarding_provider.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/onboarding/presentation/splash_screen.dart';
import '../../features/pending_orders/presentation/pending_orders_screen.dart';
import '../../features/workspace_detail/presentation/workspace_detail_screen.dart';
import '../../features/reports/presentation/reports_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../invites/pending_invite.dart';
import 'app_redirect.dart';
import 'app_routes.dart';
import 'main_shell.dart';

/// Bridges Riverpod state changes to go_router's `refreshListenable`.
class _RouterRefresh extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _RouterRefresh();
  ref.listen<AuthState>(authControllerProvider, (_, _) => refresh.refresh());
  ref.listen<bool>(onboardingSeenProvider, (_, _) => refresh.refresh());
  ref.listen(pendingInviteProvider, (_, _) => refresh.refresh());
  ref.onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      return resolveRedirect(
        location: state.uri.path,
        isAuthenticated: auth.isAuthenticated,
        isResolved: auth.status != AuthStatus.unknown,
        needsDisplayName: auth.needsDisplayName,
        onboardingSeen: ref.read(onboardingSeenProvider),
        hasPendingInvite: ref.read(pendingInviteProvider) != null,
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (_, _) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: AppRoutes.login,
        builder: (_, _) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, _) => const RegisterScreen(),
      ),
      GoRoute(
        path: AppRoutes.nameSetup,
        builder: (_, _) => const NameSetupScreen(),
      ),
      GoRoute(
        path: AppRoutes.join,
        builder: (_, state) => JoinInviteScreen(
          initialToken: state.uri.queryParameters['token'],
          initialCode: state.uri.queryParameters['code'],
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => MainShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.workspaces,
                builder: (_, _) => const HomeScreen(),
                routes: [
                  GoRoute(
                    path: ':workspaceId',
                    builder: (_, state) => WorkspaceDetailScreen(
                      workspaceId: state.pathParameters['workspaceId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.pending,
                builder: (_, _) => const PendingOrdersScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.reports,
                builder: (_, _) => const ReportsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                builder: (_, _) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
