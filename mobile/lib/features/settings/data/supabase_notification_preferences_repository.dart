import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/app_exception.dart';
import '../domain/notification_preferences.dart';

/// Reads/writes `public.notification_preferences` under RLS (own row only).
class SupabaseNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  SupabaseNotificationPreferencesRepository({required SupabaseClient client})
      : _client = client;

  final SupabaseClient _client;

  String get _userId {
    final id = _client.auth.currentUser?.id;
    if (id == null || id.isEmpty) {
      throw const AppException(
        type: AppExceptionType.unauthorized,
        code: 'no_session',
        message: 'No authenticated user.',
        statusCode: 401,
      );
    }
    return id;
  }

  @override
  Future<NotificationPreferences> getMine() async {
    try {
      final userId = _userId;
      final row = await _client
          .from('notification_preferences')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      if (row == null) {
        final inserted = await _client
            .from('notification_preferences')
            .upsert({
              'user_id': userId,
              ...const NotificationPreferences.defaults().toJson(),
            })
            .select()
            .single();
        return NotificationPreferences.fromJson(
          Map<String, dynamic>.from(inserted),
        );
      }

      return NotificationPreferences.fromJson(Map<String, dynamic>.from(row));
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException(
        type: AppExceptionType.server,
        code: 'notification_prefs_load_failed',
        message: error.toString(),
      );
    }
  }

  @override
  Future<NotificationPreferences> updateMine(
    NotificationPreferences prefs,
  ) async {
    try {
      final userId = _userId;
      final row = await _client
          .from('notification_preferences')
          .upsert({
            'user_id': userId,
            ...prefs.toJson(),
          })
          .select()
          .single();
      return NotificationPreferences.fromJson(Map<String, dynamic>.from(row));
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException(
        type: AppExceptionType.server,
        code: 'notification_prefs_save_failed',
        message: error.toString(),
      );
    }
  }
}

/// In-memory / local fallback when Supabase is not configured (Go Dio path).
class MemoryNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  NotificationPreferences _prefs = const NotificationPreferences.defaults();

  @override
  Future<NotificationPreferences> getMine() async => _prefs;

  @override
  Future<NotificationPreferences> updateMine(
    NotificationPreferences prefs,
  ) async {
    _prefs = prefs;
    return _prefs;
  }
}
