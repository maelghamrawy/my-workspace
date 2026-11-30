/// Supplies an FCM device token for `PATCH /me`.
///
/// The default implementation returns null. That is the graceful path when
/// Firebase is not configured in this build: settings skips the profile
/// update instead of failing startup.
abstract interface class PushTokenSource {
  Future<String?> readToken();
}

class UnavailablePushTokenSource implements PushTokenSource {
  const UnavailablePushTokenSource();

  @override
  Future<String?> readToken() async => null;
}
