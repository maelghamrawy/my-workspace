import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../storage/prefs_store.dart';
import '../storage/storage_providers.dart';
import 'invite_link.dart';

/// Holds an invite captured from a deep link while the user is signed out.
///
/// Entries older than [PrefsStore.pendingInviteTtl] are ignored.
class PendingInviteNotifier extends Notifier<InviteCredential?> {
  @override
  InviteCredential? build() {
    final prefs = ref.read(prefsStoreProvider);
    // Fire-and-forget purge of expired rows; getters already hide them.
    if (prefs.isPendingInviteExpired) {
      Future<void>.microtask(prefs.clearExpiredPendingInvite);
      return null;
    }
    final token = prefs.pendingInviteToken;
    if (token != null && token.isNotEmpty) {
      return InviteCredential.token(token);
    }
    final code = prefs.pendingInviteCode;
    if (code != null && code.isNotEmpty) {
      return InviteCredential.code(code);
    }
    return null;
  }

  Future<void> set(InviteCredential credential) async {
    state = credential.isEmpty ? null : credential;
    final prefs = ref.read(prefsStoreProvider);
    if (credential.hasToken) {
      await prefs.setPendingInvite(token: credential.token, code: null);
    } else if (credential.hasCode) {
      await prefs.setPendingInvite(token: null, code: credential.code);
    } else {
      await prefs.clearPendingInvite();
    }
  }

  Future<void> clear() async {
    state = null;
    await ref.read(prefsStoreProvider).clearPendingInvite();
  }
}

final pendingInviteProvider =
    NotifierProvider<PendingInviteNotifier, InviteCredential?>(
  PendingInviteNotifier.new,
);
