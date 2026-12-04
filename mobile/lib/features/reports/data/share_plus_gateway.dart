import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/report_models.dart';
import '../domain/reports_repository.dart';

/// Writes the export to a temp file, then opens the platform share sheet.
class SharePlusReportGateway implements ReportShareGateway {
  SharePlusReportGateway({
    Future<Directory> Function()? temporaryDirectory,
    SharePlus? sharePlus,
  })  : _temporaryDirectory =
            temporaryDirectory ?? getTemporaryDirectory,
        _sharePlus = sharePlus ?? SharePlus.instance;

  final Future<Directory> Function() _temporaryDirectory;
  final SharePlus _sharePlus;

  @override
  Future<void> share(ReportFile file) async {
    final dir = await _temporaryDirectory();
    final safeName = file.filename.replaceAll(RegExp(r'[\\/]+'), '_');
    final path = '${dir.path}/$safeName';
    final diskFile = File(path);
    await diskFile.writeAsBytes(Uint8List.fromList(file.bytes), flush: true);

    await _sharePlus.share(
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
