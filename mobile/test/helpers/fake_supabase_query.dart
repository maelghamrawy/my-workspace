import 'dart:async';

import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart' as sb;

/// Shared Postgrest fakes matching the #26 auth test style.
class FakePostgrestFilterBuilder<T> extends Fake
    implements sb.PostgrestFilterBuilder<T> {
  FakePostgrestFilterBuilder(this._result, {Object? error}) : _error = error;

  final dynamic _result;
  final Object? _error;

  void _throwIfNeeded() {
    final error = _error;
    if (error != null) throw error;
  }

  @override
  sb.PostgrestFilterBuilder<T> eq(String column, Object value) {
    _throwIfNeeded();
    return this;
  }

  @override
  sb.PostgrestFilterBuilder<T> neq(String column, Object value) => this;

  @override
  sb.PostgrestTransformBuilder<T> order(
    String column, {
    bool ascending = true,
    bool nullsFirst = false,
    String? referencedTable,
  }) =>
      FakePostgrestTransformBuilder<T>(_result, error: _error);

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestList> select([
    String columns = '*',
  ]) {
    _throwIfNeeded();
    if (_result is List) {
      return FakePostgrestTransformBuilder<sb.PostgrestList>(
        _result as sb.PostgrestList,
        error: _error,
      );
    }
    if (_result == null) {
      return FakePostgrestTransformBuilder<sb.PostgrestList>(
        <sb.PostgrestMap>[],
        error: _error,
      );
    }
    return FakePostgrestTransformBuilder<sb.PostgrestList>(
      <sb.PostgrestMap>[_result as sb.PostgrestMap],
      error: _error,
    );
  }

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap?> maybeSingle() {
    _throwIfNeeded();
    return FakePostgrestTransformBuilder<sb.PostgrestMap?>(
      _result as sb.PostgrestMap?,
      error: _error,
    );
  }

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap> single() {
    _throwIfNeeded();
    return FakePostgrestTransformBuilder<sb.PostgrestMap>(
      _result as sb.PostgrestMap,
      error: _error,
    );
  }

  @override
  Future<U> then<U>(
    FutureOr<U> Function(T value) onValue, {
    Function? onError,
  }) {
    _throwIfNeeded();
    return Future<T>.value(_normalize(_result) as T)
        .then(onValue, onError: onError);
  }
}

class FakePostgrestTransformBuilder<T> extends Fake
    implements sb.PostgrestTransformBuilder<T> {
  FakePostgrestTransformBuilder(this._value, {Object? error}) : _error = error;

  final T _value;
  final Object? _error;

  void _throwIfNeeded() {
    final error = _error;
    if (error != null) throw error;
  }

  @override
  sb.PostgrestTransformBuilder<T> order(
    String column, {
    bool ascending = true,
    bool nullsFirst = false,
    String? referencedTable,
  }) =>
      this;

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap> single() {
    _throwIfNeeded();
    final normalized = _normalize(_value);
    return FakePostgrestTransformBuilder<sb.PostgrestMap>(
      normalized is List
          ? normalized.first as sb.PostgrestMap
          : normalized as sb.PostgrestMap,
      error: _error,
    );
  }

  @override
  sb.PostgrestTransformBuilder<sb.PostgrestMap?> maybeSingle() {
    _throwIfNeeded();
    return FakePostgrestTransformBuilder<sb.PostgrestMap?>(
      _normalize(_value) as sb.PostgrestMap?,
      error: _error,
    );
  }

  @override
  Future<U> then<U>(
    FutureOr<U> Function(T value) onValue, {
    Function? onError,
  }) {
    _throwIfNeeded();
    return Future<T>.value(_normalize(_value) as T)
        .then(onValue, onError: onError);
  }
}

dynamic _normalize(dynamic value) {
  if (value is List) {
    return <Map<String, dynamic>>[
      for (final item in value)
        if (item is Map) Map<String, dynamic>.from(item),
    ];
  }
  if (value is Map) {
    return Map<String, dynamic>.from(value);
  }
  return value;
}

class MockSupabaseClient extends Mock implements sb.SupabaseClient {}

class MockGoTrueClient extends Mock implements sb.GoTrueClient {}

class MockFunctionsClient extends Mock implements sb.FunctionsClient {}

class MockSupabaseQueryBuilder extends Mock implements sb.SupabaseQueryBuilder {}

class MockRealtimeChannel extends Mock implements sb.RealtimeChannel {}
