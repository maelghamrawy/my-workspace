import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/invites/pending_invite.dart';
import '../../../../core/network/app_exception.dart';
import '../../../../core/network/network_providers.dart';
import '../../../../core/notifications/push_notification_service.dart';
import '../../../../core/storage/storage_providers.dart';
import '../../../../core/supabase/supabase_provider.dart';
import '../../data/auth_repository_impl.dart';
import '../../data/supabase_auth_repository.dart';
import '../../domain/auth_repository.dart';
import 'auth_state.dart';

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  final supabaseClient = ref.watch(supabaseClientProvider);
  if (supabaseClient != null) {
    return SupabaseAuthRepository(
      client: supabaseClient,
      pushNotificationService: ref.watch(pushNotificationServiceProvider),
    );
  }
  return AuthRepositoryImpl(
    dio: ref.watch(dioProvider),
    tokenStore: ref.watch(tokenStoreProvider),
  );
});

/// Owns the session: bootstrap from stored tokens, login, register, sign out.
class AuthController extends Notifier<AuthState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    // The API client could not refresh the session — drop back to login.
    ref.listen<int>(sessionExpiredProvider, (_, _) {
      state = const AuthState.unauthenticated();
    });
    return const AuthState.unknown();
  }

  /// Resolves the initial state from stored tokens.
  Future<void> bootstrap() async {
    if (state.status != AuthStatus.unknown) return;
    try {
      if (!await _repo.hasTokens()) {
        state = const AuthState.unauthenticated();
        return;
      }
      final user = await _repo.getMe();
      state = AuthState.authenticated(user);
    } on AppException catch (e) {
      if (e.type == AppExceptionType.unauthorized) {
        await _repo.signOut();
      }
      state = const AuthState.unauthenticated();
    }
  }

  /// Throws [AppException] on failure.
  Future<void> login({required String email, required String password}) async {
    final session = await _repo.login(email: email, password: password);
    state = AuthState.authenticated(session.user);
  }

  /// Throws [AppException] on failure.
  Future<void> register({
    required String email,
    required String password,
    String? locale,
    String? theme,
  }) async {
    final session = await _repo.register(
      email: email,
      password: password,
      locale: locale,
      theme: theme,
    );
    state = AuthState.authenticated(session.user);
  }

  /// `PATCH /me` with the chosen display name. Throws [AppException].
  Future<void> setDisplayName(String name) async {
    await updateProfile(displayName: name.trim());
  }

  /// `PATCH /me` for the fields the caller sets. Throws [AppException].
  Future<void> updateProfile({
    String? displayName,
    String? locale,
    String? theme,
    String? fcmToken,
  }) async {
    final user = await _repo.patchMe(
      displayName: displayName,
      locale: locale,
      theme: theme,
      fcmToken: fcmToken,
    );
    state = AuthState.authenticated(user);
  }

  /// Best-effort sync of device preferences to the profile.
  Future<void> syncPreferences({String? locale, String? theme}) async {
    if (!state.isAuthenticated) return;
    try {
      final user = await _repo.patchMe(locale: locale, theme: theme);
      state = AuthState.authenticated(user);
    } on AppException {
      // Preferences are persisted locally; the server copy can catch up later.
    }
  }

  Future<void> signOut() async {
    await _repo.signOut();
    await ref.read(pendingInviteProvider.notifier).clear();
    state = const AuthState.unauthenticated();
  }

  /// Permanently deletes the current user's account and resets auth state.
  /// Throws [AppException] on failure.
  Future<void> deleteAccount() async {
    await _repo.deleteAccount();
    await ref.read(pendingInviteProvider.notifier).clear();
    state = const AuthState.unauthenticated();
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
