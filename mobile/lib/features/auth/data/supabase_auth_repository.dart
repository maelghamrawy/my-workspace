import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/network/app_exception.dart';
import '../../../core/notifications/push_notification_service.dart';
import '../../../core/storage/auth_tokens.dart';
import '../domain/app_user.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_session.dart';

/// Supabase implementation of [AuthRepository] backed by Supabase Auth,
/// `public.profiles`, and the `delete-account` Edge Function.
class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository({
    required sb.SupabaseClient client,
    PushNotificationService? pushNotificationService,
  }) : _client = client,
       _pushNotificationService = pushNotificationService;

  static const int maxDisplayNameLength = 80;

  final sb.SupabaseClient _client;
  final PushNotificationService? _pushNotificationService;

  @override
  Future<AuthSession> register({
    required String email,
    required String password,
    String? displayName,
    String? locale,
    String? theme,
  }) async {
    return _guard(() async {
      final trimmedName = displayName?.trim();
      final response = await _client.auth.signUp(
        email: email,
        password: password,
        data: {
          if (trimmedName != null && trimmedName.isNotEmpty)
            'display_name': trimmedName,
        },
      );

      final authUser = response.user;
      if (authUser == null) {
        throw const AppException(
          type: AppExceptionType.unknown,
          code: 'missing_user',
          message: 'Registration did not return a user.',
        );
      }

      var profile = await _ensureProfile(authUser);
      if (locale != null || theme != null) {
        try {
          profile = await patchMe(locale: locale, theme: theme);
        } on AppException {
          // Best-effort preference sync; do not fail registration if the
          // profile row was already created with defaults.
        }
      }

      _syncPushTokenInBackground();

      return AuthSession(
        user: profile,
        tokens: _tokensFromSession(response.session),
      );
    });
  }

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    return _guard(() async {
      final response = await _client.auth.signInWithPassword(
        email: email,
        password: password,
      );

      final authUser = response.user;
      if (authUser == null) {
        throw const AppException(
          type: AppExceptionType.unauthorized,
          code: 'invalid_credentials',
          message: 'Sign in did not return a user.',
          statusCode: 401,
        );
      }

      final profile = await _ensureProfile(authUser);
      _syncPushTokenInBackground();

      return AuthSession(
        user: profile,
        tokens: _tokensFromSession(response.session),
      );
    });
  }

  @override
  Future<AuthTokens> refresh() async {
    return _guard(() async {
      final response = await _client.auth.refreshSession();
      final session = response.session;
      if (session == null) {
        throw const AppException(
          type: AppExceptionType.unauthorized,
          code: 'no_session',
          message: 'No active session to refresh.',
          statusCode: 401,
        );
      }
      return _tokensFromSession(session);
    });
  }

  @override
  Future<AppUser> getMe() async {
    return _guard(() async {
      final authUser = _client.auth.currentUser;
      if (authUser == null) {
        throw const AppException(
          type: AppExceptionType.unauthorized,
          code: 'no_session',
          message: 'No authenticated user.',
          statusCode: 401,
        );
      }
      return _ensureProfile(authUser);
    });
  }

  @override
  Future<AppUser> patchMe({
    String? displayName,
    String? locale,
    String? theme,
    String? fcmToken,
  }) async {
    return _guard(() async {
      final authUser = _client.auth.currentUser;
      if (authUser == null) {
        throw const AppException(
          type: AppExceptionType.unauthorized,
          code: 'no_session',
          message: 'No authenticated user.',
          statusCode: 401,
        );
      }

      final payload = <String, dynamic>{};
      if (displayName != null) {
        final trimmed = displayName.trim();
        if (trimmed.isEmpty || trimmed.length > maxDisplayNameLength) {
          throw const AppException(
            type: AppExceptionType.validation,
            code: 'invalid_display_name',
            message: 'Display name must be between 1 and 80 characters.',
            statusCode: 400,
          );
        }
        payload['display_name'] = trimmed;
      }
      if (locale != null) payload['locale'] = locale;
      if (theme != null) payload['theme'] = theme;
      if (fcmToken != null) payload['fcm_token'] = fcmToken;

      if (payload.isEmpty) {
        return _ensureProfile(authUser);
      }

      final row = await _client
          .from('profiles')
          .update(payload)
          .eq('id', authUser.id)
          .select()
          .single();

      return AppUser.fromJson(Map<String, dynamic>.from(row));
    });
  }

  @override
  Future<void> signOut() async {
    await _clearPushState();
    await _guard(() => _client.auth.signOut());
  }

  @override
  Future<void> deleteAccount() async {
    await _guard(() async {
      final response = await _client.functions.invoke('delete-account');
      if (response.status >= 400) {
        throw AppException(
          type: AppException.typeForStatus(response.status),
          code: 'delete_account_failed',
          message: _extractFunctionErrorMessage(response.data) ??
              'Edge function request failed.',
          statusCode: response.status,
        );
      }
    });

    await _clearPushState();
    try {
      await _client.auth.signOut();
    } catch (_) {
      // Local session cleanup is best-effort once the server has deleted the user.
    }
  }

  @override
  Future<bool> hasTokens() async => _client.auth.currentSession != null;

  Future<AppUser> _ensureProfile(sb.User authUser) async {
    final existing = await _client
        .from('profiles')
        .select()
        .eq('id', authUser.id)
        .maybeSingle();

    if (existing != null) {
      return AppUser.fromJson(Map<String, dynamic>.from(existing));
    }

    final metadataName = authUser.userMetadata?['display_name'];
    final displayName = metadataName is String ? metadataName.trim() : '';

    final inserted = await _client
        .from('profiles')
        .upsert({
          'id': authUser.id,
          'email': authUser.email ?? '',
          'display_name': displayName,
        })
        .select()
        .single();

    return AppUser.fromJson(Map<String, dynamic>.from(inserted));
  }

  void _syncPushTokenInBackground() {
    final push = _pushNotificationService;
    if (push == null) return;
    unawaited(
      push.syncTokenWithBackend((token) async {
        await patchMe(fcmToken: token);
      }).catchError((Object _) {
        // Non-fatal: push token sync can retry later.
      }),
    );
  }

  Future<void> _clearPushState() async {
    try {
      await _pushNotificationService?.dispose();
    } catch (_) {
      // Non-fatal cleanup.
    }
  }

  AuthTokens _tokensFromSession(sb.Session? session) {
    return AuthTokens(
      accessToken: session?.accessToken ?? '',
      refreshToken: session?.refreshToken ?? '',
    );
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AppException {
      rethrow;
    } on sb.AuthException catch (e) {
      throw mapAuthException(e);
    } on sb.PostgrestException catch (e) {
      throw mapPostgrestException(e);
    } on sb.FunctionException catch (e) {
      throw mapFunctionException(e);
    } catch (e) {
      throw AppException(
        type: AppExceptionType.unknown,
        code: 'unknown',
        message: e.toString(),
      );
    }
  }

  /// Maps a Supabase [sb.AuthException] to the app's [AppException] hierarchy.
  static AppException mapAuthException(sb.AuthException e) {
    final status = int.tryParse(e.statusCode ?? '');
    final lowerMessage = e.message.toLowerCase();
    final code = e.code ?? 'auth_error';

    AppExceptionType type;
    if (code == 'user_already_exists' ||
        lowerMessage.contains('already registered') ||
        lowerMessage.contains('already exists') ||
        status == 409) {
      type = AppExceptionType.conflict;
    } else if (code == 'invalid_credentials' ||
        lowerMessage.contains('invalid login credentials') ||
        status == 401) {
      type = AppExceptionType.unauthorized;
    } else if (lowerMessage.contains('socketexception') ||
        lowerMessage.contains('network') ||
        lowerMessage.contains('failed host lookup')) {
      type = AppExceptionType.network;
    } else if (status == 400 || status == 422) {
      type = AppExceptionType.validation;
    } else if (status != null) {
      type = AppException.typeForStatus(status);
    } else {
      type = AppExceptionType.unknown;
    }

    return AppException(
      type: type,
      code: code,
      message: e.message,
      statusCode: status,
    );
  }

  /// Maps a Supabase [sb.PostgrestException] to [AppException].
  static AppException mapPostgrestException(sb.PostgrestException e) {
    final code = e.code ?? 'postgrest_error';
    final AppExceptionType type;
    switch (code) {
      case '23505':
        type = AppExceptionType.conflict;
      case '42501':
        type = AppExceptionType.forbidden;
      case 'PGRST116':
        type = AppExceptionType.notFound;
      case '22P02':
      case '23514':
      case '23502':
        type = AppExceptionType.validation;
      default:
        type = AppExceptionType.server;
    }

    return AppException(
      type: type,
      code: code,
      message: e.message,
    );
  }

  /// Maps a Supabase [sb.FunctionException] to [AppException].
  static AppException mapFunctionException(sb.FunctionException e) {
    return AppException(
      type: AppException.typeForStatus(e.status),
      code: 'function_error',
      message: _extractFunctionErrorMessage(e.details) ??
          e.reasonPhrase ??
          'Edge function failed.',
      statusCode: e.status,
    );
  }

  static String? _extractFunctionErrorMessage(Object? data) {
    if (data is Map) {
      final error = data['error'];
      if (error is Map && error['message'] is String) {
        return error['message'] as String;
      }
      if (data['message'] is String) {
        return data['message'] as String;
      }
    }
    if (data is String && data.isNotEmpty) {
      return data;
    }
    return null;
  }
}
