import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/core/storage/auth_tokens.dart';
import 'package:my_workspace/core/storage/token_store.dart';
import 'package:my_workspace/features/auth/data/auth_repository_impl.dart';

class MockDio extends Mock implements Dio {}

class FakeOptions extends Fake implements Options {}

const _userJson = {
  'id': '11111111-1111-1111-1111-111111111111',
  'email': 'sam@example.com',
  'display_name': 'Sam',
  'locale': 'en-US',
  'theme': 'system',
  'created_at': '2026-11-01T10:00:00Z',
};

Response<Map<String, dynamic>> _ok(Map<String, dynamic> data, [int code = 200]) =>
    Response<Map<String, dynamic>>(
      requestOptions: RequestOptions(path: ''),
      statusCode: code,
      data: data,
    );

void main() {
  late MockDio dio;
  late InMemoryTokenStore store;
  late AuthRepositoryImpl repo;

  setUpAll(() => registerFallbackValue(FakeOptions()));

  setUp(() {
    dio = MockDio();
    store = InMemoryTokenStore();
    repo = AuthRepositoryImpl(dio: dio, tokenStore: store);
  });

  Map<String, dynamic> envelope() => {
        'user': _userJson,
        'access_token': 'access-1',
        'refresh_token': 'refresh-1',
        'expires_in': 3600,
      };

  test('login posts credentials, stores tokens and returns the user', () async {
    when(
      () => dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: any(named: 'data'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async => _ok(envelope()));

    final session = await repo.login(
      email: 'sam@example.com',
      password: 'correct-horse-battery',
    );

    expect(session.user.displayName, 'Sam');
    expect(session.user.email, 'sam@example.com');
    expect(
      await store.read(),
      const AuthTokens(accessToken: 'access-1', refreshToken: 'refresh-1'),
    );
    final captured = verify(
      () => dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: captureAny(named: 'data'),
        options: captureAny(named: 'options'),
      ),
    ).captured;
    expect(captured[0], {
      'email': 'sam@example.com',
      'password': 'correct-horse-battery',
    });
    expect((captured[1] as Options).extra?['skipAuth'], isTrue);
  });

  test('register sends locale and theme, omits an empty display name', () async {
    when(
      () => dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: any(named: 'data'),
        options: any(named: 'options'),
      ),
    ).thenAnswer((_) async => _ok(envelope(), 201));

    final session = await repo.register(
      email: 'sam@example.com',
      password: 'correct-horse-battery',
      locale: 'ar-EG',
      theme: 'dark',
    );

    expect(session.tokens.accessToken, 'access-1');
    final body = verify(
      () => dio.post<Map<String, dynamic>>(
        '/auth/register',
        data: captureAny(named: 'data'),
        options: any(named: 'options'),
      ),
    ).captured.single as Map<String, dynamic>;
    expect(body, {
      'email': 'sam@example.com',
      'password': 'correct-horse-battery',
      'locale': 'ar-EG',
      'theme': 'dark',
    });
  });

  test('login failure surfaces a typed AppException', () async {
    final request = RequestOptions(path: '/auth/login');
    when(
      () => dio.post<Map<String, dynamic>>(
        '/auth/login',
        data: any(named: 'data'),
        options: any(named: 'options'),
      ),
    ).thenThrow(
      DioException(
        requestOptions: request,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: request,
          statusCode: 401,
          data: {
            'error': {
              'code': 'invalid_credentials',
              'message': 'Bad credentials',
              'details': <String, dynamic>{},
            },
          },
        ),
      ),
    );

    await expectLater(
      repo.login(email: 'a@b.co', password: 'x'),
      throwsA(
        isA<AppException>()
            .having((e) => e.type, 'type', AppExceptionType.unauthorized)
            .having((e) => e.code, 'code', 'invalid_credentials'),
      ),
    );
    expect(await store.read(), isNull);
  });

  test('getMe and patchMe map the user object', () async {
    when(() => dio.get<Map<String, dynamic>>('/me'))
        .thenAnswer((_) async => _ok(_userJson));
    when(
      () => dio.patch<Map<String, dynamic>>(
        '/me',
        data: any(named: 'data'),
      ),
    ).thenAnswer(
      (_) async => _ok({..._userJson, 'display_name': 'Samira'}),
    );

    expect((await repo.getMe()).id, _userJson['id']);
    final patched = await repo.patchMe(displayName: 'Samira');
    expect(patched.displayName, 'Samira');
    verify(
      () => dio.patch<Map<String, dynamic>>(
        '/me',
        data: {'display_name': 'Samira'},
      ),
    ).called(1);
  });

  test('refresh posts the stored refresh token and rotates the pair', () async {
    await store.save(
      const AuthTokens(accessToken: 'old', refreshToken: 'refresh-old'),
    );
    when(
      () => dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: any(named: 'data'),
        options: any(named: 'options'),
      ),
    ).thenAnswer(
      (_) async => _ok({
        'access_token': 'access-2',
        'refresh_token': 'refresh-2',
        'expires_in': 3600,
      }),
    );

    final tokens = await repo.refresh();

    expect(tokens.accessToken, 'access-2');
    expect((await store.read())!.refreshToken, 'refresh-2');
    verify(
      () => dio.post<Map<String, dynamic>>(
        '/auth/refresh',
        data: {'refresh_token': 'refresh-old'},
        options: any(named: 'options'),
      ),
    ).called(1);
  });

  test('refresh without a session throws unauthorized', () async {
    await expectLater(
      repo.refresh(),
      throwsA(
        isA<AppException>()
            .having((e) => e.type, 'type', AppExceptionType.unauthorized),
      ),
    );
  });

  test('signOut clears stored tokens', () async {
    await store.save(
      const AuthTokens(accessToken: 'a', refreshToken: 'r'),
    );
    await repo.signOut();
    expect(await repo.hasTokens(), isFalse);
  });
}
