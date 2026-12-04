import 'package:supabase_flutter/supabase_flutter.dart' as sb;

import '../../../core/network/app_exception.dart';
import '../../shopping/data/supabase_shopping_repository.dart';
import '../domain/report_models.dart';
import '../domain/reports_repository.dart';
import 'on_device_report_exporter.dart';

/// Supabase implementation of [ReportsRepository].
///
/// Loads summary / consumption via RPCs and generates PDF / Excel on-device.
class SupabaseReportsRepository implements ReportsRepository {
  SupabaseReportsRepository({
    required sb.SupabaseClient client,
    OnDeviceReportExporter? exporter,
    bool arabicExports = false,
  })  : _client = client,
        _exporter = exporter ?? OnDeviceReportExporter(),
        _arabicExports = arabicExports;

  final sb.SupabaseClient _client;
  final OnDeviceReportExporter _exporter;
  final bool _arabicExports;

  @override
  Future<ReportSummary> summary({
    required String from,
    required String to,
  }) {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'get_reports_summary',
        params: {
          'p_from': from,
          'p_to': to,
        },
      );
      return ReportSummary.fromJson(_asJsonMap(response));
    });
  }

  @override
  Future<ConsumptionReport> consumption({
    required String billingCycle,
  }) {
    return _guard(() async {
      final response = await _client.rpc<dynamic>(
        'get_consumption_report',
        params: {
          'p_billing_cycle': billingCycle,
        },
      );
      return ConsumptionReport.fromJson(_asJsonMap(response));
    });
  }

  @override
  Future<ReportFile> export({
    required ReportExportKind kind,
    required String from,
    required String to,
  }) {
    return _guard(() async {
      final report = await summary(from: from, to: to);
      switch (kind) {
        case ReportExportKind.pdf:
          return _exporter.exportPdf(report, arabic: _arabicExports);
        case ReportExportKind.xlsx:
          return _exporter.exportXlsx(report);
      }
    });
  }

  Map<String, dynamic> _asJsonMap(dynamic response) {
    if (response is Map<String, dynamic>) return response;
    if (response is Map) return Map<String, dynamic>.from(response);
    throw const AppException(
      type: AppExceptionType.server,
      code: 'invalid_rpc_response',
      message: 'Reports RPC did not return expected JSON.',
    );
  }

  Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on AppException {
      rethrow;
    } on sb.AuthException catch (e) {
      throw SupabaseShoppingRepository.mapAuthException(e);
    } on sb.PostgrestException catch (e) {
      throw SupabaseShoppingRepository.mapPostgrestException(e);
    } on sb.FunctionException catch (e) {
      throw SupabaseShoppingRepository.mapFunctionException(e);
    } catch (e) {
      throw AppException(
        type: AppExceptionType.unknown,
        code: 'unknown',
        message: e.toString(),
      );
    }
  }
}
