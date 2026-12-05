import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/storage/prefs_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late PrefsStore prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsStore(await SharedPreferences.getInstance());
  });

  test('pending invite is readable within 24h', () async {
    await prefs.setPendingInvite(token: 'a' * 64);
    expect(prefs.pendingInviteToken, 'a' * 64);
    expect(prefs.isPendingInviteExpired, isFalse);
  });

  test('pending invite older than 24h is ignored', () async {
    await prefs.setPendingInvite(token: 'a' * 64);
    final raw = await SharedPreferences.getInstance();
    final old = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 25))
        .millisecondsSinceEpoch;
    await raw.setInt('pending_invite_at_ms', old);

    expect(prefs.isPendingInviteExpired, isTrue);
    expect(prefs.pendingInviteToken, isNull);
    await prefs.clearExpiredPendingInvite();
    expect(raw.getString('pending_invite_token'), isNull);
  });

  test('pending invite without timestamp is treated as expired', () async {
    final raw = await SharedPreferences.getInstance();
    await raw.setString('pending_invite_code', 'HOME7K2A');
    expect(prefs.isPendingInviteExpired, isTrue);
    expect(prefs.pendingInviteCode, isNull);
  });

  test('clearPendingInvite removes all keys', () async {
    await prefs.setPendingInvite(code: 'HOME7K2A');
    await prefs.clearPendingInvite();
    expect(prefs.pendingInviteCode, isNull);
    expect(prefs.pendingInviteStoredAtMs, isNull);
  });
}
