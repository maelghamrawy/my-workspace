import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/report_models.dart';
import '../domain/reports_repository.dart';

/// Invokes the platform share sheet. Injectable for unit tests.
typedef ReportShareInvoker = Future<void> Function(ShareParams params);

/// Writes the export to a temp file, then opens the platform share sheet.
class SharePlusReportGateway implements ReportShareGateway {
  SharePlusReportGateway({
    Future<Directory> Function()? temporaryDirectory,
    ReportShareInvoker? share,
  })  : _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
        _share = share ?? _defaultShare;

  final Future<Directory> Function() _temporaryDirectory;
  final ReportShareInvoker _share;

  static Future<void> _defaultShare(ShareParams params) =>
      SharePlus.instance.share(params);

  @override
  Future<void> share(ReportFile file) async {
    final dir = await _temporaryDirectory();
    final safeName = file.filename.replaceAll(RegExp(r'[\\/]+'), '_');
    final path = '${dir.path}/$safeName';
    final diskFile = File(path);
    await diskFile.writeAsBytes(Uint8List.fromList(file.bytes), flush: true);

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
  }
}
