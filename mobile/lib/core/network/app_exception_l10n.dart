import 'package:easy_localization/easy_localization.dart';

import 'app_exception.dart';

extension AppExceptionL10n on AppException {
  /// Localized, user-facing message.
  String get userMessage => l10nKey.tr();
}
