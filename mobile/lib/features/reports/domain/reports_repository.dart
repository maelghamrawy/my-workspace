import 'report_models.dart';

/// Monthly reports: summary, product consumption, and file export.
abstract interface class ReportsRepository {
  Future<ReportSummary> summary({required String from, required String to});

  Future<ConsumptionReport> consumption({required String billingCycle});

  Future<ReportFile> export({
    required ReportExportKind kind,
    required String from,
    required String to,
  });
}

/// Hands a downloaded report to the platform share sheet.
abstract interface class ReportShareGateway {
  Future<void> share(ReportFile file);
}
