import 'package:dio/dio.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/auth_interceptor.dart';
import '../../../core/storage/auth_tokens.dart';
import '../../../core/storage/token_store.dart';
import '../domain/app_user.dart';
import '../domain/auth_repository.dart';
import '../domain/auth_session.dart';

/// REST implementation of [AuthRepository] over the shared [Dio] client.
class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl({required Dio dio, required TokenStore tokenStore})
      : _dio = dio,
        _tokenStore = tokenStore;

  final Dio _dio;
  final TokenStore _tokenStore;

  @override
  Future<AuthSession> register({
    required String email,
    required String password,
    String? displayName,
    String? locale,
    String? theme,
  }) async {
    final data = await _request(
      () => _dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: {
          'email': email,
          'password': password,
          if (displayName != null && displayName.isNotEmpty)
            'display_name': displayName,
          'locale': ?locale,
          'theme': ?theme,
        },
        options: AuthInterceptor.skipAuth,
      ),
    );
    return _sessionFrom(data);
  }

  @override
  Future<AuthSession> login({
    required String email,
    required String password,
  }) async {
    final data = await _request(
      () => _dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: {'email': email, 'password': password},
        options: AuthInterceptor.skipAuth,
      ),
    );
    return _sessionFrom(data);
  }

  @override
  Future<AuthTokens> refresh() async {
    final current = await _tokenStore.read();
    if (current == null) {
      throw const AppException(
        type: AppExceptionType.unauthorized,
        code: 'no_session',
        message: 'No refresh token available',
        statusCode: 401,
      );
    }
    final data = await _request(
      () => _dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': current.refreshToken},
        options: AuthInterceptor.skipAuth,
      ),
    );
    final tokens = AuthTokens.fromJson(data);
    await _tokenStore.save(tokens);
    return tokens;
  }

  @override
  Future<AppUser> getMe() async {
    final data = await _request(() => _dio.get<Map<String, dynamic>>('/me'));
    return AppUser.fromJson(data);
  }

  @override
  Future<AppUser> patchMe({
    String? displayName,
    String? locale,
    String? theme,
    String? fcmToken,
  }) async {
    final data = await _request(
      () => _dio.patch<Map<String, dynamic>>(
        '/me',
        data: {
          'display_name': ?displayName,
          'locale': ?locale,
          'theme': ?theme,
          'fcm_token': ?fcmToken,
        },
      ),
    );
    return AppUser.fromJson(data);
  }

  @override
  Future<void> signOut() => _tokenStore.clear();

  @override
  Future<void> deleteAccount() async {
    await _request(() => _dio.delete<Map<String, dynamic>>('/me'));
    await _tokenStore.clear();
  }

  @override
  Future<bool> hasTokens() async => (await _tokenStore.read()) != null;

  Future<AuthSession> _sessionFrom(Map<String, dynamic> data) async {
    final tokens = AuthTokens.fromJson(data);
    await _tokenStore.save(tokens);
    return AuthSession(
      user: AppUser.fromJson(data['user'] as Map<String, dynamic>),
      tokens: tokens,
    );
  }

  Future<Map<String, dynamic>> _request(
    Future<Response<Map<String, dynamic>>> Function() send,
  ) async {
    try {
      final response = await send();
      final body = response.data;
      if (body == null) {
        throw const AppException(
          type: AppExceptionType.unknown,
          code: 'empty_response',
          message: 'Empty response body',
        );
      }
      return body;
    } on DioException catch (e) {
      throw AppException.fromDio(e);
    }
  }
}
