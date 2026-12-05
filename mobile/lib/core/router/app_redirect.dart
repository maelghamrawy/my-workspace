import 'app_routes.dart';

/// Where the current auth state sends the user, or `null` to stay put.
///
/// splash → (no tokens) onboarding on first launch, otherwise login →
/// (authenticated, no display name) name setup → tab shell (or `/join` when
/// a pending invite deep link is waiting).
String? resolveRedirect({
  required String location,
  required bool isAuthenticated,
  required bool isResolved,
  required bool needsDisplayName,
  required bool onboardingSeen,
  bool hasPendingInvite = false,
}) {
  if (!isResolved) {
    return location == AppRoutes.splash ? null : AppRoutes.splash;
  }

  if (!isAuthenticated) {
    const open = {
      AppRoutes.onboarding,
      AppRoutes.login,
      AppRoutes.register,
      AppRoutes.join,
    };
    if (open.contains(location)) return null;
    if (location.startsWith('${AppRoutes.join}?')) return null;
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
  if (preAuth.contains(location)) {
    return hasPendingInvite ? AppRoutes.join : AppRoutes.workspaces;
  }
  return null;
}
