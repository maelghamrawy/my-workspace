import 'package:equatable/equatable.dart';

/// Authenticated user profile (`GET /me`). No avatar by design.
class AppUser extends Equatable {
  const AppUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.locale,
    required this.theme,
    this.createdAt,
  });

  factory AppUser.fromJson(Map<String, dynamic> json) {
    final created = json['created_at'];
    return AppUser(
      id: json['id'] as String,
      email: json['email'] as String,
      displayName: (json['display_name'] as String?) ?? '',
      locale: (json['locale'] as String?) ?? 'ar-EG',
      theme: (json['theme'] as String?) ?? 'system',
      createdAt: created is String ? DateTime.tryParse(created) : null,
    );
  }

  final String id;
  final String email;
  final String displayName;
  final String locale;
  final String theme;
  final DateTime? createdAt;

  bool get needsDisplayName => displayName.trim().isEmpty;

  @override
  List<Object?> get props =>
      [id, email, displayName, locale, theme, createdAt];
}
