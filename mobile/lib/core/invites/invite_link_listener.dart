import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:go_router/go_router.dart';

import '../../features/invites/join_invite_screen.dart';
import 'invite_link.dart';
import 'pending_invite.dart';

/// Listens for custom-scheme / HTTPS invite links and routes to `/join`.
class InviteLinkListener {
  InviteLinkListener({
    required this.pending,
    required this.router,
    AppLinks? appLinks,
    bool? enablePlatformChannels,
  })  : _appLinks = appLinks ?? AppLinks(),
        _enablePlatformChannels =
            enablePlatformChannels ?? !_runningUnderFlutterTest;

  final PendingInviteNotifier pending;
  final GoRouter router;
  final AppLinks _appLinks;
  final bool _enablePlatformChannels;
  StreamSubscription<Uri>? _sub;
  var _started = false;

  static bool get _runningUnderFlutterTest =>
      Platform.environment.containsKey('FLUTTER_TEST');

  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (!_enablePlatformChannels) return;

    try {
      final initial = await _appLinks.getInitialLink();
      if (initial != null) {
        await _handle(initial);
      }
    } on Object {
      // Missing platform channels — ignore.
    }

    try {
      _sub = _appLinks.uriLinkStream.listen(
        (uri) {
          unawaited(_handle(uri));
        },
        onError: (_) {},
        cancelOnError: false,
      );
    } on Object {
      // Same: unit/widget tests have no plugin.
    }
  }

  Future<void> _handle(Uri uri) async {
    final credential = InviteLinks.parse(uri);
    if (credential == null || credential.isEmpty) return;
    await openInviteCredential(
      pending: pending,
      router: router,
      credential: credential,
    );
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }
}
