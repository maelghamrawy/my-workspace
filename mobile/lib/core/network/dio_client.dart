import 'package:dio/dio.dart';

import '../storage/token_store.dart';
import 'api_config.dart';
import 'auth_interceptor.dart';
import 'error_interceptor.dart';

BaseOptions _baseOptions(String baseUrl) => BaseOptions(
      baseUrl: baseUrl,
      connectTimeout: ApiConfig.connectTimeout,
      receiveTimeout: ApiConfig.receiveTimeout,
      contentType: Headers.jsonContentType,
      responseType: ResponseType.json,
    );

/// Creates the shared API client: Bearer auth, refresh-on-401, error mapping.
Dio createDio({
  required TokenStore tokenStore,
  required void Function() onSessionExpired,
  String baseUrl = ApiConfig.baseUrl,
  Dio? refreshDio,
}) {
  final dio = Dio(_baseOptions(baseUrl));
  dio.interceptors.addAll([
    AuthInterceptor(
      dio: dio,
      refreshDio: refreshDio ?? Dio(_baseOptions(baseUrl)),
      tokenStore: tokenStore,
      onSessionExpired: onSessionExpired,
    ),
    ErrorMappingInterceptor(),
  ]);
  return dio;
}
