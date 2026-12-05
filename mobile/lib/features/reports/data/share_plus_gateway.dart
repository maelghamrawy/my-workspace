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

/// Resolves the last-modified time of a temp artifact. Injectable for tests.
typedef ReportShareModifiedAt = Future<DateTime> Function(
  FileSystemEntity entity,
);

/// Writes the export into a unique temp subdirectory, opens the platform share
/// sheet, then schedules delayed deletion of that subdirectory.
///
/// Also sweeps **aged** `bayt-share-*` directories and loose `bayt-summary-*.png`
/// files left from earlier shares (PDF/Excel use the same gated path). Fresh
/// grace-period dirs are left alone so share targets can keep reading them.
class SharePlusReportGateway implements ReportShareGateway {
  SharePlusReportGateway({
    Future<Directory> Function()? temporaryDirectory,
    ReportShareInvoker? share,
    Duration cleanupDelay = const Duration(seconds: 30),
    Duration staleThreshold = const Duration(minutes: 10),
    ReportShareCleanupScheduler? scheduleCleanup,
    String Function()? shareSessionId,
    DateTime Function()? clock,
    ReportShareModifiedAt? modifiedAt,
  })  : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
        _share = share ?? _defaultShare,
        _cleanupDelay = cleanupDelay,
        _staleThreshold = staleThreshold,
        _scheduleCleanup = scheduleCleanup ?? _defaultScheduleCleanup,
        _shareSessionId = shareSessionId ?? _defaultShareSessionId,
        _clock = clock ?? DateTime.now,
        _modifiedAt = modifiedAt ?? _defaultModifiedAt;

  /// Prefix for per-share temp directories under the OS temp root.
  static const shareDirPrefix = 'bayt-share-';

  /// Legacy / summary PNG basename prefix swept from the temp root.
  static const summaryFilePrefix = 'bayt-summary-';

  final Future<Directory> Function() _temporaryDirectory;
  final ReportShareInvoker _share;
  final Duration _cleanupDelay;
  final Duration _staleThreshold;
  final ReportShareCleanupScheduler _scheduleCleanup;
  final String Function() _shareSessionId;
  final DateTime Function() _clock;
  final ReportShareModifiedAt _modifiedAt;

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
        // Best-effort: aged artifacts are also swept on a later share.
      }
    });
  }

  static String _defaultShareSessionId() {
    final now = DateTime.now().microsecondsSinceEpoch;
    final random = Random().nextInt(0x7fffffff);
    return '$now-$random';
  }

  static Future<DateTime> _defaultModifiedAt(FileSystemEntity entity) async {
    final stat = await entity.stat();
    return stat.modified;
  }

  @override
  Future<void> share(ReportFile file) async {
    final root = await _temporaryDirectory();
    final sessionId = _shareSessionId();
    await sweepStaleShareArtifacts(root, excludeSessionId: sessionId);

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

  /// Removes `bayt-share-*` directories and loose `bayt-summary-*.png` files whose
  /// mtime is older than [staleThreshold] (default 10 minutes).
  ///
  /// Never deletes the directory for [excludeSessionId] (the share about to
  /// start). Called at the start of each [share]. Public for unit tests.
  Future<void> sweepStaleShareArtifacts(
    Directory root, {
    String? excludeSessionId,
  }) async {
    if (!await root.exists()) return;
    final cutoff = _clock().subtract(_staleThreshold);
    final excludedName =
        excludeSessionId == null ? null : '$shareDirPrefix$excludeSessionId';
    try {
      await for (final entity in root.list(followLinks: false)) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (entity is Directory && name.startsWith(shareDirPrefix)) {
          if (excludedName != null && name == excludedName) continue;
          if (await _isOlderThan(entity, cutoff)) {
            await _deleteQuietly(entity);
          }
        } else if (entity is File &&
            name.startsWith(summaryFilePrefix) &&
            name.toLowerCase().endsWith('.png')) {
          if (await _isOlderThan(entity, cutoff)) {
            await _deleteQuietly(entity);
          }
        }
      }
    } catch (_) {
      // Best-effort sweep.
    }
  }

  Future<bool> _isOlderThan(FileSystemEntity entity, DateTime cutoff) async {
    try {
      final modified = await _modifiedAt(entity);
      return modified.isBefore(cutoff);
    } catch (_) {
      return false;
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
