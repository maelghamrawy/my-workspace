import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/report_models.dart';
import '../domain/reports_repository.dart';

/// Invokes the platform share sheet. Injectable for unit tests.
typedef ReportShareInvoker = Future<void> Function(ShareParams params);

/// Schedules a best-effort cleanup after [delay]. Injectable so tests can run
/// the action immediately or capture pending work.
typedef ReportShareCleanupScheduler = void Function(
  Duration delay,
  Future<void> Function() action,
);

/// Writes the export into a unique temp subdirectory, opens the platform share
/// sheet, then schedules delayed deletion of that subdirectory.
///
/// Also sweeps stale `bayt-share-*` directories and loose `bayt-summary-*.png`
/// files left from earlier shares (PDF/Excel use the same gated path).
class SharePlusReportGateway implements ReportShareGateway {
  SharePlusReportGateway({
    Future<Directory> Function()? temporaryDirectory,
    ReportShareInvoker? share,
    Duration cleanupDelay = const Duration(seconds: 30),
    ReportShareCleanupScheduler? scheduleCleanup,
    String Function()? shareSessionId,
  })  : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
        _share = share ?? _defaultShare,
        _cleanupDelay = cleanupDelay,
        _scheduleCleanup = scheduleCleanup ?? _defaultScheduleCleanup,
        _shareSessionId = shareSessionId ?? _defaultShareSessionId;

  /// Prefix for per-share temp directories under the OS temp root.
  static const shareDirPrefix = 'bayt-share-';

  /// Legacy / summary PNG basename prefix swept from the temp root.
  static const summaryFilePrefix = 'bayt-summary-';

  final Future<Directory> Function() _temporaryDirectory;
  final ReportShareInvoker _share;
  final Duration _cleanupDelay;
  final ReportShareCleanupScheduler _scheduleCleanup;
  final String Function() _shareSessionId;

  static Future<void> _defaultShare(ShareParams params) =>
      SharePlus.instance.share(params);

  static void _defaultScheduleCleanup(
    Duration delay,
    Future<void> Function() action,
  ) {
    Future<void>.delayed(delay, () async {
      try {
        await action();
      } catch (_) {
        // Best-effort: temp files are also swept on the next share.
      }
    });
  }

  static String _defaultShareSessionId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final random = Random().nextInt(0x7fffffff);
    return '$now-$random';
  }

  @override
  Future<void> share(ReportFile file) async {
    final root = await _temporaryDirectory();
    await sweepStaleShareArtifacts(root);

    final sessionId = _shareSessionId();
    final shareDir = Directory('${root.path}/$shareDirPrefix$sessionId');
    await shareDir.create(recursive: true);

    final safeName = file.filename.replaceAll(RegExp(r'[\\/]+'), '_');
    final path = '${shareDir.path}/$safeName';
    final diskFile = File(path);
    await diskFile.writeAsBytes(Uint8List.fromList(file.bytes), flush: true);

    try {
      await _share(
        ShareParams(
          files: [
            XFile(
              path,
              mimeType: file.mimeType,
              name: safeName,
            ),
          ],
          fileNameOverrides: [safeName],
        ),
      );
    } finally {
      _scheduleCleanup(_cleanupDelay, () => _deleteQuietly(shareDir));
    }
  }

  /// Removes prior `bayt-share-*` directories and loose `bayt-summary-*.png` files.
  ///
  /// Called at the start of each [share]. Public for unit tests.
  Future<void> sweepStaleShareArtifacts(Directory root) async {
    if (!await root.exists()) return;
    try {
      await for (final entity in root.list(followLinks: false)) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (entity is Directory && name.startsWith(shareDirPrefix)) {
          await _deleteQuietly(entity);
        } else if (entity is File &&
            name.startsWith(summaryFilePrefix) &&
            name.toLowerCase().endsWith('.png')) {
          await _deleteQuietly(entity);
        }
      }
    } catch (_) {
      // Best-effort sweep.
    }
  }

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) {
        await entity.delete(recursive: true);
      }
    } catch (_) {}
  }
}

/// Builds a unique on-device summary PNG filename for [cycle] (`YYYY-MM`).
String summaryShareFilename(
  String cycle, {
  String? uniqueSuffix,
}) {
  final suffix =
      uniqueSuffix ?? DateTime.now().microsecondsSinceEpoch.toString();
  final safeCycle = cycle.replaceAll(RegExp(r'[\\/]+'), '_');
  return 'bayt-summary-$safeCycle-$suffix.png';
}
