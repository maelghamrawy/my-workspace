import 'dart:typed_data';

import 'package:share_plus/share_plus.dart';

import '../domain/report_models.dart';
import '../domain/reports_repository.dart';

/// Opens the platform share sheet so the user can save or open the file.
class SharePlusReportGateway implements ReportShareGateway {
  @override
  Future<void> share(ReportFile file) {
    return SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            Uint8List.fromList(file.bytes),
            mimeType: file.mimeType,
            name: file.filename,
          ),
        ],
        fileNameOverrides: [file.filename],
      ),
    );
  }
}
