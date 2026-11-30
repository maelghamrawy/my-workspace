import 'package:dio/dio.dart';

import '../storage/auth_tokens.dart';
import '../storage/token_store.dart';

/// Adds the Bearer access token and transparently refreshes it once on 401.
///
/// Requests flagged with [skipAuthKey] (login, register, refresh) never get a
/// token and are never retried. When refreshing fails because the refresh
/// token is rejected, the session is cleared and [onSessionExpired] fires.
class AuthInterceptor extends QueuedInterceptor {
  AuthInterceptor({
    required Dio dio,
    required Dio refreshDio,
    required TokenStore tokenStore,
    required void Function() onSessionExpired,
  })  : _dio = dio,
        _refreshDio = refreshDio,
        _tokenStore = tokenStore,
        _onSessionExpired = onSessionExpired;

  static const String skipAuthKey = 'skipAuth';
  static const String retriedKey = 'authRetried';

  final Dio _dio;
  final Dio _refreshDio;
  final TokenStore _tokenStore;
  final void Function() _onSessionExpired;

  /// Options to mark a request as unauthenticated.
  static Options get skipAuth => Options(extra: {skipAuthKey: true});

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra[skipAuthKey] != true) {
      final tokens = await _tokenStore.read();
      if (tokens != null) {
        options.headers['Authorization'] = 'Bearer ${tokens.accessToken}';
      }
    }
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final request = err.requestOptions;
    final shouldRefresh = err.response?.statusCode == 401 &&
        request.extra[skipAuthKey] != true &&
        request.extra[retriedKey] != true;
    if (!shouldRefresh) {
      handler.next(err);
      return;
    }

    final stored = await _tokenStore.read();
    if (stored == null) {
      handler.next(err);
      return;
    }

    var accessToken = stored.accessToken;
    final sentWith = request.headers['Authorization'];
    // Another queued request may already have refreshed the pair.
    final alreadyRefreshed = sentWith != null && sentWith != 'Bearer $accessToken';

    if (!alreadyRefreshed) {
      final refreshed = await _refresh(stored.refreshToken);
      if (refreshed == null) {
        handler.next(err);
        return;
      }
      accessToken = refreshed.accessToken;
    }

    try {
      request.headers['Authorization'] = 'Bearer $accessToken';
      request.extra[retriedKey] = true;
      // Retry on an interceptor-free client: this queued interceptor is still
      // handling the first error, so re-entering the main client would
      // deadlock if the retry failed as well.
      final retryDio = Dio()..httpClientAdapter = _dio.httpClientAdapter;
      final response = await retryDio.fetch<dynamic>(request);
      handler.resolve(response);
    } on DioException catch (retryError) {
      handler.next(retryError);
    }
  }

  /// Returns new tokens, or `null` when refresh failed.
  Future<AuthTokens?> _refresh(String refreshToken) async {
    try {
      final response = await _refreshDio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': refreshToken},
        options: skipAuth,
      );
      final data = response.data;
      if (data == null) throw StateError('Empty refresh response');
      final tokens = AuthTokens.fromJson(data);
      await _tokenStore.save(tokens);
      return tokens;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      // Only a rejected refresh token ends the session; network errors keep it.
      if (status != null && status >= 400 && status < 500) {
        await _expire();
      }
      return null;
    } catch (_) {
      await _expire();
      return null;
    }
  }

  Future<void> _expire() async {
    await _tokenStore.clear();
    _onSessionExpired();
  }
}
