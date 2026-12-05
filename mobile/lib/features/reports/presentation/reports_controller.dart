import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../auth/presentation/providers/auth_controller.dart';
import '../../shopping/domain/billing_cycle.dart';
import '../data/on_device_report_exporter.dart';
import '../data/reports_repository_impl.dart';
import '../data/share_plus_gateway.dart';
import '../data/supabase_reports_repository.dart';
import '../domain/report_models.dart';
import '../domain/reports_repository.dart';
import '../domain/summary_share_snapshot.dart';
import 'reports_state.dart';

/// Builds a PNG [ReportFile] from a [SummaryShareSnapshot] (injectable in tests).
typedef SummaryShareCapture = Future<ReportFile> Function(
  SummaryShareSnapshot snapshot,
);

final onDeviceReportExporterProvider = Provider<OnDeviceReportExporter>(
  (ref) => OnDeviceReportExporter(),
);

/// PDF exports use Arabic/RTL layout when the signed-in profile locale is `ar*`.
final reportExportArabicProvider = Provider<bool>((ref) {
  final locale = ref.watch(authControllerProvider).user?.locale ?? '';
  return locale.toLowerCase().startsWith('ar');
});

final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  final supabaseClient = ref.watch(supabaseClientProvider);
  final exporter = ref.watch(onDeviceReportExporterProvider);
  final arabicExports = ref.watch(reportExportArabicProvider);
  if (supabaseClient != null) {
    return SupabaseReportsRepository(
      client: supabaseClient,
      exporter: exporter,
      arabicExports: arabicExports,
    );
  }
  return ReportsRepositoryImpl(
    dio: ref.watch(dioProvider),
    exporter: exporter,
    arabicExports: arabicExports,
  );
});

final reportShareGatewayProvider = Provider<ReportShareGateway>(
  (ref) => SharePlusReportGateway(),
);

/// Optional override for summary-image capture (tests inject a fake PNG).
/// When null, the Reports screen uses [captureSummaryShareCard].
final summaryShareCaptureProvider = Provider<SummaryShareCapture?>((ref) => null);

/// Clock for the "current month" cap on the stepper. Tests pin this.
final reportClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class ReportsController extends Notifier<ReportsState> {
  ReportsRepository get _repo => ref.read(reportsRepositoryProvider);

  @override
  ReportsState build() {
    final now = ref.read(reportClockProvider)();
    return ReportsState(cycle: BillingCycle.fromDate(now));
  }

  String get currentCycle =>
      BillingCycle.fromDate(ref.read(reportClockProvider)());

  bool get canAdvance => state.cycle.compareTo(currentCycle) < 0;

  Future<void> load({String? cycle}) async {
    final next = cycle ?? state.cycle;
    state = state.copyWith(cycle: next, loading: true, clearError: true);
    try {
      final summary = await _repo.summary(from: next, to: next);
      final consumption = await _repo.consumption(billingCycle: next);
      if (!ref.mounted) return;
      state = state.copyWith(
        cycle: next,
        summary: summary,
        consumption: consumption,
        loading: false,
        clearError: true,
      );
    } on AppException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(loading: false, error: error);
    }
  }

  Future<void> shift(int months) async {
    if (months > 0 && !canAdvance) return;
    await load(cycle: BillingCycle.shift(state.cycle, months));
  }

  void show(ReportPane pane) {
    state = state.copyWith(pane: pane);
  }

  Future<void> export(ReportExportKind kind) async {
    if (state.exporting != null || state.sharingSummary || state.loading) {
      return;
    }
    state = state.copyWith(exporting: kind, clearExportError: true);
    try {
      final file = await _repo.export(
        kind: kind,
        from: state.cycle,
        to: state.cycle,
      );
      await ref.read(reportShareGatewayProvider).share(file);
      if (!ref.mounted) return;
      state = state.copyWith(clearExporting: true);
    } on AppException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(clearExporting: true, exportError: error);
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        clearExporting: true,
        exportError: AppException(
          type: AppExceptionType.unknown,
          code: 'share_failed',
          message: error.toString(),
        ),
      );
    }
  }

  /// Renders a branded monthly summary image and opens the system share sheet.
  ///
  /// [capture] paints the card (usually [captureSummaryShareCard]); inject a
  /// fake in unit tests. No data is uploaded — only the local PNG is shared.
  /// [arabic] follows the current UI locale so RTL matches the Reports screen.
  Future<void> shareSummary({
    required bool hideAmounts,
    required bool arabic,
    required SummaryShareCapture capture,
  }) async {
    if (state.exporting != null || state.sharingSummary || state.loading) {
      return;
    }
    state = state.copyWith(sharingSummary: true, clearExportError: true);
    try {
      final snapshot = SummaryShareSnapshot.fromReports(
        cycle: state.cycle,
        summary: state.summary,
        consumption: state.consumption,
        hideAmounts: hideAmounts,
        arabic: arabic,
      );
      final file = await capture(snapshot);
      await ref.read(reportShareGatewayProvider).share(file);
      if (!ref.mounted) return;
      state = state.copyWith(sharingSummary: false);
    } on AppException catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(sharingSummary: false, exportError: error);
    } catch (error) {
      if (!ref.mounted) return;
      state = state.copyWith(
        sharingSummary: false,
        exportError: AppException(
          type: AppExceptionType.unknown,
          code: 'share_failed',
          message: error.toString(),
        ),
      );
    }
  }
}

final reportsControllerProvider =
    NotifierProvider<ReportsController, ReportsState>(ReportsController.new);
