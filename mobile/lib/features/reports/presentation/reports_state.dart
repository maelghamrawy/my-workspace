import 'package:equatable/equatable.dart';

import '../../../core/network/app_exception.dart';
import '../domain/report_models.dart';

enum ReportPane { workspaces, consumption }

class ReportsState extends Equatable {
  const ReportsState({
    required this.cycle,
    this.summary,
    this.consumption,
    this.pane = ReportPane.workspaces,
    this.loading = true,
    this.error,
    this.exporting,
    this.sharingSummary = false,
    this.exportError,
  });

  final String cycle;
  final ReportSummary? summary;
  final ConsumptionReport? consumption;
  final ReportPane pane;
  final bool loading;
  final AppException? error;
  final ReportExportKind? exporting;
  final bool sharingSummary;
  final AppException? exportError;

  ReportsState copyWith({
    String? cycle,
    ReportSummary? summary,
    ConsumptionReport? consumption,
    ReportPane? pane,
    bool? loading,
    AppException? error,
    bool clearError = false,
    ReportExportKind? exporting,
    bool clearExporting = false,
    bool? sharingSummary,
    AppException? exportError,
    bool clearExportError = false,
  }) {
    return ReportsState(
      cycle: cycle ?? this.cycle,
      summary: summary ?? this.summary,
      consumption: consumption ?? this.consumption,
      pane: pane ?? this.pane,
      loading: loading ?? this.loading,
      error: clearError ? null : error ?? this.error,
      exporting: clearExporting ? null : exporting ?? this.exporting,
      sharingSummary: sharingSummary ?? this.sharingSummary,
      exportError: clearExportError ? null : exportError ?? this.exportError,
    );
  }

  @override
  List<Object?> get props => [
        cycle,
        summary,
        consumption,
        pane,
        loading,
        error,
        exporting,
        sharingSummary,
        exportError,
      ];
}
