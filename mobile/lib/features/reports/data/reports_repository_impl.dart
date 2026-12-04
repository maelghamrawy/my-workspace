import 'package:dio/dio.dart';

import '../../../core/network/app_exception.dart';
import '../domain/report_models.dart';
import '../domain/reports_repository.dart';
import 'on_device_report_exporter.dart';

/// Dio (Go API) implementation. Summary/consumption still hit the HTTP API;
/// PDF/Excel are generated on-device from the summary payload.
class ReportsRepositoryImpl implements ReportsRepository {
  ReportsRepositoryImpl({
    required Dio dio,
    OnDeviceReportExporter? exporter,
    bool arabicExports = false,
  })  : _dio = dio,
        _exporter = exporter ?? OnDeviceReportExporter(),
        _arabicExports = arabicExports;

  final Dio _dio;
  final OnDeviceReportExporter _exporter;
  final bool _arabicExports;

  @override
  Future<ReportSummary> summary({
    required String from,
    required String to,
  }) async {
    final data = await _json(
      () => _dio.get<Map<String, dynamic>>(
        '/reports/summary',
        queryParameters: {'from': from, 'to': to},
      ),
    );
    return ReportSummary.fromJson(data);
  }

  @override
  Future<ConsumptionReport> consumption({
    required String billingCycle,
  }) async {
    final data = await _json(
      () => _dio.get<Map<String, dynamic>>(
        '/reports/consumption',
        queryParameters: {'billing_cycle': billingCycle},
      ),
    );
    return ConsumptionReport.fromJson(data);
  }

  @override
  Future<ReportFile> export({
    required ReportExportKind kind,
    required String from,
    required String to,
  }) async {
    try {
      final report = await summary(from: from, to: to);
      switch (kind) {
        case ReportExportKind.pdf:
          return await _exporter.exportPdf(report, arabic: _arabicExports);
        case ReportExportKind.xlsx:
          return await _exporter.exportXlsx(report);
      }
    } on AppException {
      rethrow;
    } catch (error) {
      throw AppException(
        type: AppExceptionType.unknown,
        code: 'export_failed',
        message: error.toString(),
      );
    }
  }

  Future<Map<String, dynamic>> _json(
    Future<Response<Map<String, dynamic>>> Function() send,
  ) async {
    try {
      final response = await send();
      return response.data ?? const {};
    } on DioException catch (error) {
      throw AppException.fromDio(error);
    }
  }
}
