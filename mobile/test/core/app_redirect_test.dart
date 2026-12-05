import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/router/app_redirect.dart';
import 'package:my_workspace/core/router/app_routes.dart';

String? _redirect(
  String location, {
  bool authed = false,
  bool resolved = true,
  bool needsName = false,
  bool seen = false,
}) =>
    resolveRedirect(
      location: location,
      isAuthenticated: authed,
      isResolved: resolved,
      needsDisplayName: needsName,
      onboardingSeen: seen,
    );

void main() {
  test('unresolved session stays on splash', () {
    expect(_redirect('/x', resolved: false), AppRoutes.splash);
    expect(_redirect(AppRoutes.splash, resolved: false), isNull);
  });

  test('no tokens: first launch goes to onboarding, later to login', () {
    expect(_redirect(AppRoutes.splash), AppRoutes.onboarding);
    expect(_redirect(AppRoutes.splash, seen: true), AppRoutes.login);
    expect(_redirect(AppRoutes.workspaces, seen: true), AppRoutes.login);
  });

  test('unauthenticated users may open onboarding, login, register and join',
      () {
    for (final route in [
      AppRoutes.onboarding,
      AppRoutes.login,
      AppRoutes.register,
      AppRoutes.join,
    ]) {
      expect(_redirect(route, seen: true), isNull);
    }
  });

  test('authenticated without display name is sent to name setup', () {
    expect(
      _redirect(AppRoutes.login, authed: true, needsName: true),
      AppRoutes.nameSetup,
    );
    expect(
      _redirect(AppRoutes.workspaces, authed: true, needsName: true),
      AppRoutes.nameSetup,
    );
    expect(
      _redirect(AppRoutes.nameSetup, authed: true, needsName: true),
      isNull,
    );
  });

  test('authenticated users leave pre-auth routes for the shell', () {
    for (final route in [
      AppRoutes.splash,
      AppRoutes.onboarding,
      AppRoutes.login,
      AppRoutes.register,
      AppRoutes.nameSetup,
    ]) {
      expect(_redirect(route, authed: true), AppRoutes.workspaces);
    }
    expect(_redirect(AppRoutes.reports, authed: true), isNull);
  });
}
