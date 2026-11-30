import 'package:my_workspace/core/network/app_exception.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:my_workspace/features/reports/domain/reports_repository.dart';

class FakeReportsRepository implements ReportsRepository {
  FakeReportsRepository({
    this.summaryResult = const ReportSummary(from: '', to: '', workspaces: []),
    this.consumptionResult =
        const ConsumptionReport(billingCycle: '', items: []),
    this.file = const ReportFile(
      bytes: [1, 2, 3],
      filename: 'report.pdf',
      mimeType: 'application/pdf',
    ),
    this.error,
    this.exportError,
  });

  ReportSummary summaryResult;
  ConsumptionReport consumptionResult;
  ReportFile file;
  AppException? error;
  AppException? exportError;
  String? lastFrom;
  String? lastCycle;
  ReportExportKind? lastExport;
  int summaryCalls = 0;

  @override
  Future<ReportSummary> summary({
    required String from,
    required String to,
  }) async {
    summaryCalls += 1;
    lastFrom = from;
    if (error != null) throw error!;
    return ReportSummary(
      from: from,
      to: to,
      workspaces: summaryResult.workspaces,
    );
  }

  @override
  Future<ConsumptionReport> consumption({
    required String billingCycle,
  }) async {
    lastCycle = billingCycle;
    if (error != null) throw error!;
    return ConsumptionReport(
      billingCycle: billingCycle,
      items: consumptionResult.items,
    );
  }

  @override
  Future<ReportFile> export({
    required ReportExportKind kind,
    required String from,
    required String to,
  }) async {
    lastExport = kind;
    lastFrom = from;
    if (exportError != null) throw exportError!;
    final extension = kind == ReportExportKind.pdf ? 'pdf' : 'xlsx';
    return ReportFile(
      bytes: file.bytes,
      filename: 'report-$from-$to.$extension',
      mimeType: file.mimeType,
    );
  }
}

class RecordingShareGateway implements ReportShareGateway {
  ReportFile? last;
  Object? failure;

  @override
  Future<void> share(ReportFile file) async {
    if (failure != null) throw failure!;
    last = file;
  }
}
