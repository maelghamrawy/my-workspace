import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/network/app_exception.dart';

DioException _httpError(int status, Object? body) {
  final request = RequestOptions(path: '/x');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response<dynamic>(
      requestOptions: request,
      statusCode: status,
      data: body,
    ),
  );
}

void main() {
  test('maps the API error envelope from JSON', () {
    final e = AppException.fromJson(
      {
        'error': {
          'code': 'validation_failed',
          'message': 'renewal_day is required for recurring workspaces',
          'details': {'field': 'renewal_day'},
        },
      },
      statusCode: 400,
    );
    expect(e.type, AppExceptionType.validation);
    expect(e.code, 'validation_failed');
    expect(e.message, contains('renewal_day'));
    expect(e.details, {'field': 'renewal_day'});
    expect(e.statusCode, 400);
    expect(e.l10nKey, 'errors.validation');
  });

  test('tolerates a body without the envelope', () {
    final e = AppException.fromJson({'oops': true}, statusCode: 500);
    expect(e.type, AppExceptionType.server);
    expect(e.code, 'unknown');
  });

  test('maps HTTP statuses to typed exceptions', () {
    expect(AppException.typeForStatus(401), AppExceptionType.unauthorized);
    expect(AppException.typeForStatus(403), AppExceptionType.forbidden);
    expect(AppException.typeForStatus(404), AppExceptionType.notFound);
    expect(AppException.typeForStatus(409), AppExceptionType.conflict);
    expect(AppException.typeForStatus(503), AppExceptionType.server);
    expect(AppException.typeForStatus(null), AppExceptionType.unknown);
  });

  test('fromDio reads the envelope from the response', () {
    final e = AppException.fromDio(
      _httpError(409, {
        'error': {'code': 'email_taken', 'message': 'Email exists'},
      }),
    );
    expect(e.type, AppExceptionType.conflict);
    expect(e.code, 'email_taken');
    expect(e.message, 'Email exists');
  });

  test('fromDio maps connection failures to network', () {
    final e = AppException.fromDio(
      DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.connectionError,
      ),
    );
    expect(e.type, AppExceptionType.network);
  });

  test('fromDio returns an already-mapped exception unchanged', () {
    const mapped = AppException(
      type: AppExceptionType.forbidden,
      code: 'forbidden',
      message: 'no',
      statusCode: 403,
    );
    final e = AppException.fromDio(
      DioException(
        requestOptions: RequestOptions(path: '/x'),
        error: mapped,
      ),
    );
    expect(e, same(mapped));
  });
}
