import 'app_routes.dart';

/// Where the current auth state sends the user, or `null` to stay put.
///
/// splash → (no tokens) onboarding on first launch, otherwise login →
/// (authenticated, no display name) name setup → tab shell.
String? resolveRedirect({
  required String location,
  required bool isAuthenticated,
  required bool isResolved,
  required bool needsDisplayName,
  required bool onboardingSeen,
}) {
  if (!isResolved) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (!isAuthenticated) {
    const open = {AppRoutes.onboarding, AppRoutes.login, AppRoutes.register};
    if (open.contains(location)) return null;
    return onboardingSeen ? AppRoutes.login : AppRoutes.onboarding;
  }

  if (needsDisplayName) {
    return location == AppRoutes.nameSetup ? null : AppRoutes.nameSetup;
  }

  const preAuth = {
    AppRoutes.splash,
    AppRoutes.onboarding,
    AppRoutes.login,
    AppRoutes.register,
    AppRoutes.nameSetup,
  };
  return preAuth.contains(location) ? AppRoutes.workspaces : null;
}
