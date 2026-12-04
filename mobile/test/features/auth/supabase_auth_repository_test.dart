import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/features/auth/data/supabase_auth_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

class MockSupabaseClient extends Mock implements sb.SupabaseClient {}

class MockGoTrueClient extends Mock implements sb.GoTrueClient {}

class MockFunctionsClient extends Mock implements sb.FunctionsClient {}

class MockSupabaseQueryBuilder extends Mock
    implements sb.SupabaseQueryBuilder {}

class FakePostgrestFilterBuilder<T> extends Fake
    implements sb.PostgrestFilterBuilder<T> {
  FakePostgrestFilterBuilder(this._result);

  final dynamic _result;

  @override
  sb.PostgrestFilterBuilder<T> eq(String column, Object value) => this;

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestList> select([
    String columns = '*',
  ]) =>
      FakePostgrestTransformBuilder<sb.PostgrestList>(
        _result == null ? <sb.PostgrestMap>[] : <sb.PostgrestMap>[_result as sb.PostgrestMap],
      );

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap?> maybeSingle() =>
      FakePostgrestTransformBuilder<sb.PostgrestMap?>(
        _result as sb.PostgrestMap?,
      );

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap> single() =>
      FakePostgrestTransformBuilder<sb.PostgrestMap>(
        _result as sb.PostgrestMap,
      );
}

class FakePostgrestTransformBuilder<T> extends Fake
    implements sb.PostgrestTransformBuilder<T> {
  FakePostgrestTransformBuilder(this._value);

  final T _value;

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap> single() =>
      FakePostgrestTransformBuilder<sb.PostgrestMap>(
        _value is List
            ? (_value as List).first as sb.PostgrestMap
            : _value as sb.PostgrestMap,
      );

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap?> maybeSingle() =>
      FakePostgrestTransformBuilder<sb.PostgrestMap?>(
        _value as sb.PostgrestMap?,
      );

  @override
  Future<U> then<U>(
    FutureOr<U> Function(T value) onValue, {
    Function? onError,
  }) =>
      Future<T>.value(_value).then(onValue, onError: onError);
}

sb.User _sbUser({
  String id = '11111111-1111-1111-1111-111111111111',
  String email = 'sam@example.com',
  Map<String, dynamic>? metadata,
}) =>
    sb.User(
      id: id,
      appMetadata: const {},
      userMetadata: metadata ?? const {},
      aud: 'authenticated',
      email: email,
      createdAt: '2026-11-01T10:00:00Z',
    );

sb.Session _sbSession(sb.User user) => sb.Session(
      accessToken: 'sb-access',
      refreshToken: 'sb-refresh',
      tokenType: 'bearer',
      user: user,
    );

const _profileRow = <String, dynamic>{
  'id': '11111111-1111-1111-1111-111111111111',
  'email': 'sam@example.com',
  'display_name': 'Sam',
  'locale': 'en-US',
  'theme': 'dark',
  'created_at': '2026-11-01T10:00:00Z',
};

const _profileRowNoName = <String, dynamic>{
  'id': '11111111-1111-1111-1111-111111111111',
  'email': 'sam@example.com',
  'display_name': '',
  'locale': 'ar-EG',
  'theme': 'system',
  'created_at': '2026-11-01T10:00:00Z',
};

void main() {
  late MockSupabaseClient client;
  late MockGoTrueClient auth;
  late MockFunctionsClient functions;
  late MockSupabaseQueryBuilder profilesTable;
  late SupabaseAuthRepository repo;

  setUp(() {
    client = MockSupabaseClient();
    auth = MockGoTrueClient();
    functions = MockFunctionsClient();
    profilesTable = MockSupabaseQueryBuilder();

    when(() => client.auth).thenReturn(auth);
    when(() => client.functions).thenReturn(functions);
    when(() => client.from('profiles')).thenAnswer((_) => profilesTable);

    repo = SupabaseAuthRepository(client: client);
  });

  test('register returns profile with needsDisplayName when display_name is empty',
      () async {
    final user = _sbUser();
    final session = _sbSession(user);
    when(
      () => auth.signUp(
        email: 'sam@example.com',
        password: 'password123',
        data: any(named: 'data'),
      ),
    ).thenAnswer((_) async => sb.AuthResponse(session: session, user: user));
    when(() => profilesTable.select()).thenAnswer(
      (_) => FakePostgrestFilterBuilder<sb.PostgrestList>(_profileRowNoName),
    );

    final result = await repo.register(
      email: 'sam@example.com',
      password: 'password123',
    );

    expect(result.user.id, user.id);
    expect(result.user.email, 'sam@example.com');
    expect(result.user.needsDisplayName, isTrue);
    expect(result.tokens.accessToken, 'sb-access');
    expect(result.tokens.refreshToken, 'sb-refresh');
  });

  test('login authenticates and maps the profile model', () async {
    final user = _sbUser();
    final session = _sbSession(user);
    when(
      () => auth.signInWithPassword(
        email: 'sam@example.com',
        password: 'password123',
      ),
    ).thenAnswer((_) async => sb.AuthResponse(session: session, user: user));
    when(() => profilesTable.select()).thenAnswer(
      (_) => FakePostgrestFilterBuilder<sb.PostgrestList>(_profileRow),
    );

    final result = await repo.login(
      email: 'sam@example.com',
      password: 'password123',
    );

    expect(result.user.displayName, 'Sam');
    expect(result.user.locale, 'en-US');
    expect(result.user.theme, 'dark');
    expect(result.user.needsDisplayName, isFalse);
  });

  test('patchMe validates displayName length and updates profiles', () async {
    final user = _sbUser();
    when(() => auth.currentUser).thenReturn(user);

    await expectLater(
      repo.patchMe(displayName: '   '),
      throwsA(
        isA<AppException>()
            .having((e) => e.type, 'type', AppExceptionType.validation)
            .having((e) => e.code, 'code', 'invalid_display_name'),
      ),
    );

    await expectLater(
      repo.patchMe(displayName: 'a' * 81),
      throwsA(
        isA<AppException>()
            .having((e) => e.type, 'type', AppExceptionType.validation),
      ),
    );

    when(() => profilesTable.update(any())).thenAnswer(
      (_) => FakePostgrestFilterBuilder<sb.PostgrestList>({
        ..._profileRow,
        'display_name': 'Samira',
      }),
    );

    final updated = await repo.patchMe(displayName: ' Samira ');
    expect(updated.displayName, 'Samira');
    verify(() => profilesTable.update({'display_name': 'Samira'})).called(1);
  });

  test('deleteAccount invokes delete-account edge function and signs out',
      () async {
    when(() => functions.invoke('delete-account')).thenAnswer(
      (_) async => sb.FunctionResponse(status: 200, data: {'deleted': true}),
    );
    when(() => auth.signOut()).thenAnswer((_) async {});

    await repo.deleteAccount();

    verify(() => functions.invoke('delete-account')).called(1);
    verify(() => auth.signOut()).called(1);
  });

  test('deleteAccount surfaces AppException on FunctionException', () async {
    when(() => functions.invoke('delete-account')).thenThrow(
      const sb.FunctionException(
        status: 500,
        details: {'error': {'message': 'Internal error'}},
        reasonPhrase: 'Server Error',
      ),
    );

    await expectLater(
      repo.deleteAccount(),
      throwsA(
        isA<AppException>()
            .having((e) => e.type, 'type', AppExceptionType.server)
            .having((e) => e.statusCode, 'statusCode', 500),
      ),
    );
    verifyNever(() => auth.signOut());
  });

  test('hasTokens reflects currentSession and getMe restores profile',
      () async {
    final user = _sbUser();
    when(() => auth.currentSession).thenReturn(_sbSession(user));
    when(() => auth.currentUser).thenReturn(user);
    when(() => profilesTable.select()).thenAnswer(
      (_) => FakePostgrestFilterBuilder<sb.PostgrestList>(_profileRow),
    );

    expect(await repo.hasTokens(), isTrue);
    final me = await repo.getMe();
    expect(me.id, user.id);
    expect(me.displayName, 'Sam');
  });

  group('exception mapping', () {
    test('maps AuthException variants', () {
      expect(
        SupabaseAuthRepository.mapAuthException(
          const sb.AuthException(
            'Invalid login credentials',
            statusCode: '400',
            code: 'invalid_credentials',
          ),
        ).type,
        AppExceptionType.unauthorized,
      );
      expect(
        SupabaseAuthRepository.mapAuthException(
          const sb.AuthException(
            'User already registered',
            statusCode: '422',
            code: 'user_already_exists',
          ),
        ).type,
        AppExceptionType.conflict,
      );
      expect(
        SupabaseAuthRepository.mapAuthException(
          const sb.AuthException('SocketException: Failed host lookup'),
        ).type,
        AppExceptionType.network,
      );
    });

    test('maps PostgrestException variants', () {
      expect(
        SupabaseAuthRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'dup', code: '23505'),
        ).type,
        AppExceptionType.conflict,
      );
      expect(
        SupabaseAuthRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'rls', code: '42501'),
        ).type,
        AppExceptionType.forbidden,
      );
      expect(
        SupabaseAuthRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'missing', code: 'PGRST116'),
        ).type,
        AppExceptionType.notFound,
      );
      expect(
        SupabaseAuthRepository.mapPostgrestException(
          const sb.PostgrestException(message: 'check', code: '23514'),
        ).type,
        AppExceptionType.validation,
      );
    });

    test('maps FunctionException', () {
      final mapped = SupabaseAuthRepository.mapFunctionException(
        const sb.FunctionException(
          status: 401,
          details: {'message': 'Unauthorized'},
        ),
      );
      expect(mapped.type, AppExceptionType.unauthorized);
      expect(mapped.statusCode, 401);
    });
  });
}
