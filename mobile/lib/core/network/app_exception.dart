import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';

enum AppExceptionType {
  network,
  unauthorized,
  validation,
  forbidden,
  notFound,
  conflict,
  server,
  unknown,
}

/// Typed failure mapped from the API error envelope
/// `{ "error": { "code", "message", "details" } }` or from transport errors.
class AppException extends Equatable implements Exception {
  const AppException({
    required this.type,
    required this.code,
    required this.message,
    this.details = const {},
    this.statusCode,
  });

  /// Builds an exception from a decoded response body and HTTP status.
  factory AppException.fromJson(Map<String, dynamic> json, {int? statusCode}) {
    final error = json['error'];
    if (error is Map) {
      final details = error['details'];
      return AppException(
        type: typeForStatus(statusCode),
        code: (error['code'] as String?) ?? 'unknown',
        message: (error['message'] as String?) ?? '',
        details: details is Map
            ? Map<String, dynamic>.from(details)
            : const <String, dynamic>{},
        statusCode: statusCode,
      );
    }
    return AppException(
      type: typeForStatus(statusCode),
      code: 'unknown',
      message: '',
      statusCode: statusCode,
    );
  }

  /// Maps a [DioException] (HTTP error, timeout, or no connection).
  factory AppException.fromDio(DioException e) {
    final inner = e.error;
    if (inner is AppException) return inner;

    final response = e.response;
    if (response != null) {
      final data = response.data;
      if (data is Map) {
        return AppException.fromJson(
          Map<String, dynamic>.from(data),
          statusCode: response.statusCode,
        );
      }
      return AppException(
        type: typeForStatus(response.statusCode),
        code: 'http_${response.statusCode}',
        message: response.statusMessage ?? '',
        statusCode: response.statusCode,
      );
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.connectionError:
        return AppException(
          type: AppExceptionType.network,
          code: 'network_error',
          message: e.message ?? '',
        );
      default:
        return AppException(
          type: AppExceptionType.unknown,
          code: 'unknown',
          message: e.message ?? '',
        );
    }
  }

  static AppExceptionType typeForStatus(int? status) {
    switch (status) {
      case 400:
        return AppExceptionType.validation;
      case 401:
        return AppExceptionType.unauthorized;
      case 403:
        return AppExceptionType.forbidden;
      case 404:
        return AppExceptionType.notFound;
      case 409:
        return AppExceptionType.conflict;
      case null:
        return AppExceptionType.unknown;
      default:
        return status >= 500
            ? AppExceptionType.server
            : AppExceptionType.unknown;
    }
  }

  final AppExceptionType type;
  final String code;
  final String message;
  final Map<String, dynamic> details;
  final int? statusCode;

  /// Translation key (under `errors.`) for user-facing copy.
  String get l10nKey => 'errors.${type.name}';

  @override
  List<Object?> get props => [type, code, message, details, statusCode];

  @override
  String toString() => 'AppException($code, $statusCode): $message';
}
