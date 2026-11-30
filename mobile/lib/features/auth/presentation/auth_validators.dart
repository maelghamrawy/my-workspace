import 'package:easy_localization/easy_localization.dart';

/// Form validators returning localized messages (or `null` when valid).
abstract final class AuthValidators {
  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String? email(String? value) {
    final v = value?.trim() ?? '';
    if (v.isEmpty) return 'auth.required'.tr();
    return _email.hasMatch(v) ? null : 'auth.emailInvalid'.tr();
  }

  static String? password(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'auth.required'.tr();
    return v.length >= 8 ? null : 'auth.passwordShort'.tr();
  }

  static String? loginPassword(String? value) =>
      (value ?? '').isEmpty ? 'auth.required'.tr() : null;

  static String? required(String? value) =>
      (value ?? '').trim().isEmpty ? 'auth.required'.tr() : null;

  static String? Function(String?) matches(String Function() other) {
    return (value) => value == other() ? null : 'auth.passwordMismatch'.tr();
  }
}
