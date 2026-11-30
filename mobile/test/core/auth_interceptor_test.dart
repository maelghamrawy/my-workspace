import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/core/network/dio_client.dart';
import 'package:my_workspace/core/storage/auth_tokens.dart';
import 'package:my_workspace/core/storage/token_store.dart';

/// Scripted adapter: answers by `METHOD path`, recording requests.
class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, dynamic> body) =>
    ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  late InMemoryTokenStore store;
  late int expired;

  setUp(() {
    store = InMemoryTokenStore(
      const AuthTokens(accessToken: 'old', refreshToken: 'refresh-old'),
    );
    expired = 0;
  });

  Dio build(_ScriptedAdapter api, _ScriptedAdapter refreshApi) {
    final refreshDio = Dio(BaseOptions(baseUrl: 'http://test/v1'))
      ..httpClientAdapter = refreshApi;
    return createDio(
      tokenStore: store,
      baseUrl: 'http://test/v1',
      refreshDio: refreshDio,
      onSessionExpired: () => expired++,
    )..httpClientAdapter = api;
  }

  test('adds the Bearer token to protected requests', () async {
    final api = _ScriptedAdapter((_) => _json(200, {'ok': true}));
    final dio = build(api, _ScriptedAdapter((_) => _json(500, {})));

    await dio.get<dynamic>('/me');

    expect(api.requests.single.headers['Authorization'], 'Bearer old');
  });

  test('on 401 refreshes once, retries, and stores the new pair', () async {
    final api = _ScriptedAdapter((o) {
      return o.headers['Authorization'] == 'Bearer new'
          ? _json(200, {'id': 'u1'})
          : _json(401, {
              'error': {'code': 'unauthorized', 'message': 'expired'},
            });
    });
    final refreshApi = _ScriptedAdapter(
      (_) => _json(200, {
        'access_token': 'new',
        'refresh_token': 'refresh-new',
        'expires_in': 3600,
      }),
    );
    final dio = build(api, refreshApi);

    final response = await dio.get<Map<String, dynamic>>('/me');

    expect(response.data, {'id': 'u1'});
    expect(api.requests.length, 2);
    expect(refreshApi.requests.single.path, '/auth/refresh');
    expect(refreshApi.requests.single.data, {'refresh_token': 'refresh-old'});
    expect(
      await store.read(),
      const AuthTokens(accessToken: 'new', refreshToken: 'refresh-new'),
    );
    expect(expired, 0);
  });

  test('clears the session when refresh is rejected', () async {
    final api = _ScriptedAdapter(
      (_) => _json(401, {
        'error': {'code': 'unauthorized', 'message': 'expired'},
      }),
    );
    final refreshApi = _ScriptedAdapter(
      (_) => _json(401, {
        'error': {'code': 'invalid_refresh', 'message': 'nope'},
      }),
    );
    final dio = build(api, refreshApi);

    await expectLater(
      dio.get<dynamic>('/me'),
      throwsA(
        isA<DioException>().having(
          (e) => e.error,
          'mapped error',
          isA<AppException>().having(
            (a) => a.type,
            'type',
            AppExceptionType.unauthorized,
          ),
        ),
      ),
    );
    expect(await store.read(), isNull);
    expect(expired, 1);
    expect(api.requests.length, 1);
  });

  test('never retries more than once', () async {
    final api = _ScriptedAdapter(
      (_) => _json(401, {
        'error': {'code': 'unauthorized', 'message': 'still bad'},
      }),
    );
    final refreshApi = _ScriptedAdapter(
      (_) => _json(200, {
        'access_token': 'new',
        'refresh_token': 'refresh-new',
        'expires_in': 3600,
      }),
    );
    final dio = build(api, refreshApi);

    await expectLater(dio.get<dynamic>('/me'), throwsA(isA<DioException>()));
    expect(api.requests.length, 2);
    expect(refreshApi.requests.length, 1);
  });

  test('login 401 is not refreshed', () async {
    final api = _ScriptedAdapter(
      (_) => _json(401, {
        'error': {'code': 'invalid_credentials', 'message': 'bad'},
      }),
    );
    final refreshApi = _ScriptedAdapter((_) => _json(500, {}));
    final dio = build(api, refreshApi);

    await expectLater(
      dio.post<dynamic>(
        '/auth/login',
        options: Options(extra: {'skipAuth': true}),
      ),
      throwsA(isA<DioException>()),
    );
    expect(refreshApi.requests, isEmpty);
    expect(api.requests.single.headers.containsKey('Authorization'), isFalse);
  });
}
