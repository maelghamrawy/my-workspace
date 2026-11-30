import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/app_exception.dart';
import '../domain/report_models.dart';
import '../domain/reports_repository.dart';

class ReportsRepositoryImpl implements ReportsRepository {
  ReportsRepositoryImpl({required Dio dio}) : _dio = dio;

  final Dio _dio;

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
    final pdf = kind == ReportExportKind.pdf;
    final path = pdf ? '/reports/export.pdf' : '/reports/export.xlsx';
    final fallback = 'report-$from-$to.${pdf ? 'pdf' : 'xlsx'}';
    try {
      final response = await _dio.get<dynamic>(
        path,
        queryParameters: {'from': from, 'to': to},
        options: Options(
          responseType: ResponseType.bytes,
          receiveTimeout: const Duration(seconds: 60),
        ),
      );
      return ReportFile(
        bytes: _bytes(response.data),
        filename: reportAttachmentName(
          response.headers.value('content-disposition'),
          fallback,
        ),
        mimeType: pdf
            ? 'application/pdf'
            : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
    } on DioException catch (error) {
      throw AppException.fromDio(error);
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

  List<int> _bytes(Object? data) {
    if (data is Uint8List) return data;
    if (data is List<int>) return data;
    throw const AppException(
      type: AppExceptionType.unknown,
      code: 'empty_export',
      message: 'Export response was empty',
    );
  }
}
