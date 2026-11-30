import 'package:dio/dio.dart';

import 'app_exception.dart';

/// Wraps failures so `DioException.error` is always an [AppException].
class ErrorMappingInterceptor extends Interceptor {
  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    handler.next(err.copyWith(error: AppException.fromDio(err)));
  }
}
