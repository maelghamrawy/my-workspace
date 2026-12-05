import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/invites/invite_link.dart';
import '../shopping/domain/workspace.dart';

/// Opens WhatsApp with [message], falling back to the system share sheet.
typedef InviteUrlLauncher = Future<bool> Function(
  Uri uri, {
  LaunchMode mode,
});

typedef InviteCanLaunch = Future<bool> Function(Uri uri);

typedef InviteTextShare = Future<void> Function(String message);

/// Builds and shares a localized invite message for [workspace].
class InviteShare {
  InviteShare({
    InviteUrlLauncher? launchUrlFn,
    InviteTextShare? shareSheet,
    InviteCanLaunch? canLaunch,
  })  : _launchUrl = launchUrlFn ?? launchUrl,
        _shareSheet = shareSheet ?? _defaultShare,
        _canLaunch = canLaunch ?? canLaunchUrl;

  final InviteUrlLauncher _launchUrl;
  final InviteTextShare _shareSheet;
  final InviteCanLaunch _canLaunch;

  static Future<void> _defaultShare(String message) =>
      SharePlus.instance.share(ShareParams(text: message));

  String messageFor(Workspace workspace, String languageCode) {
    final link = InviteLinks.buildLink(
      inviteCode: workspace.inviteCode,
      inviteToken: workspace.inviteToken,
    ).toString();
    return InviteLinks.shareMessage(
      localeLanguageCode: languageCode,
      workspaceName: workspace.name,
      inviteCode: workspace.inviteCode,
      link: link,
    );
  }

  /// Tries `wa.me` first; on failure opens the platform share sheet.
  Future<void> shareWhatsApp(Workspace workspace, String languageCode) async {
    final message = messageFor(workspace, languageCode);
    final wa = Uri.parse(
      'https://wa.me/?text=${Uri.encodeComponent(message)}',
    );
    try {
      if (await _canLaunch(wa)) {
        final launched = await _launchUrl(
          wa,
          mode: LaunchMode.externalApplication,
        );
        if (launched) return;
      }
    } on Object {
      // Fall through to share sheet.
    }
    await _shareSheet(message);
  }

  Future<void> shareSystem(Workspace workspace, String languageCode) async {
    await _shareSheet(messageFor(workspace, languageCode));
  }
}
