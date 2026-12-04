import '../../../core/storage/auth_tokens.dart';
import 'app_user.dart';
import 'auth_session.dart';

/// Auth + profile operations. Methods throw `AppException` on failure.
abstract interface class AuthRepository {
  Future<AuthSession> register({
    required String email,
    required String password,
    String? displayName,
    String? locale,
    String? theme,
  });

  Future<AuthSession> login({required String email, required String password});

  Future<AuthTokens> refresh();

  Future<AppUser> getMe();

  Future<AppUser> patchMe({
    String? displayName,
    String? locale,
    String? theme,
    String? fcmToken,
  });

  /// Clears persisted tokens.
  Future<void> signOut();

  /// Permanently deletes the authenticated user's account and clears local state.
  Future<void> deleteAccount();

  Future<bool> hasTokens();
}
