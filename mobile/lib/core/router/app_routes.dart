abstract final class AppRoutes {
  static const splash = '/splash';
  static const onboarding = '/onboarding';
  static const login = '/login';
  static const register = '/register';
  static const nameSetup = '/name-setup';
  static const join = '/join';
  static const workspaces = '/workspaces';
  static String workspace(String id) => '/workspaces/$id';
  static const pending = '/pending';
  static const reports = '/reports';
  static const settings = '/settings';
}
