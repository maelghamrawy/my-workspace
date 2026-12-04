import 'package:bidi/bidi.dart' as bidi;
import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/report_models.dart';

/// Builds PDF / Excel report bytes entirely on-device (no backend export call).
class OnDeviceReportExporter {
  OnDeviceReportExporter({
    Future<ByteData> Function()? loadRegularFont,
    Future<ByteData> Function()? loadBoldFont,
  })  : _loadRegularFont = loadRegularFont ?? _defaultRegularFont,
        _loadBoldFont = loadBoldFont ?? _defaultBoldFont;

  final Future<ByteData> Function() _loadRegularFont;
  final Future<ByteData> Function() _loadBoldFont;

  static Future<ByteData> _defaultRegularFont() =>
      rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf');

  static Future<ByteData> _defaultBoldFont() =>
      rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf');

  /// Excel columns match the Go backend export:
  /// Workspace, Type, Billing Cycle, Budget, Spent, Order Count.
  Future<ReportFile> exportXlsx(ReportSummary summary) async {
    final book = Excel.createExcel();
    final defaultSheet = book.getDefaultSheet();
    if (defaultSheet != null && defaultSheet != 'Summary') {
      book.rename(defaultSheet, 'Summary');
    }
    final sheet = book['Summary'];

    const headers = [
      'Workspace',
      'Type',
      'Billing Cycle',
      'Budget',
      'Spent',
      'Order Count',
    ];
    for (var i = 0; i < headers.length; i++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0))
          .value = TextCellValue(headers[i]);
    }

    var row = 1;
    for (final workspace in summary.workspaces) {
      if (workspace.cycles.isEmpty) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
            .value = TextCellValue(workspace.workspaceName);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
            .value = TextCellValue(workspace.type);
        row++;
        continue;
      }
      for (final cycle in workspace.cycles) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: row))
            .value = TextCellValue(workspace.workspaceName);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: row))
            .value = TextCellValue(workspace.type);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 2, rowIndex: row))
            .value = TextCellValue(cycle.billingCycle);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 3, rowIndex: row))
            .value = TextCellValue(cycle.budgetAmount);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 4, rowIndex: row))
            .value = TextCellValue(cycle.spentAmount);
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: 5, rowIndex: row))
            .value = IntCellValue(cycle.orderCount);
        row++;
      }
    }

    final bytes = book.encode();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Excel encode produced empty output');
    }
    return ReportFile(
      bytes: bytes,
      filename: 'report-${summary.from}-${summary.to}.xlsx',
      mimeType:
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    );
  }

  /// PDF with embedded IBM Plex Sans Arabic and RTL layout when [arabic] is true.
  Future<ReportFile> exportPdf(
    ReportSummary summary, {
    bool arabic = false,
  }) async {
    final regularData = await _loadRegularFont();
    final boldData = await _loadBoldFont();
    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final direction =
        arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr;

    String shape(String value) {
      if (!arabic && !_containsArabic(value)) return value;
      // Visual order for PDF (no HarfBuzz shaping in the pdf package).
      return String.fromCharCodes(bidi.logicalToVisual(value));
    }

    final title = arabic ? 'التقرير الشهري' : 'Monthly Report';
    final rangeLabel = arabic
        ? 'من ${summary.from} إلى ${summary.to}'
        : 'From ${summary.from} to ${summary.to}';
    final emptyLabel = arabic
        ? '(لا توجد دورات مشتراة في النطاق)'
        : '(no purchased cycles in range)';

    // Title/subject land in the PDF Info dict (plain ASCII) so tests can
    // assert RTL vs LTR layout and the embedded IBM Plex Sans Arabic font.
    final doc = pw.Document(
      title: arabic ? 'Bayt Monthly Report (RTL)' : 'Bayt Monthly Report (LTR)',
      author: 'Bayt',
      subject: 'IBMPlexSansArabic',
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: direction,
        build: (context) {
          final widgets = <pw.Widget>[
            pw.Text(
              shape(title),
              style: pw.TextStyle(font: bold, fontSize: 18),
              textDirection: direction,
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              shape(rangeLabel),
              style: pw.TextStyle(font: regular, fontSize: 11),
              textDirection: direction,
            ),
            pw.SizedBox(height: 16),
          ];

          for (final workspace in summary.workspaces) {
            widgets.add(
              pw.Text(
                shape('${workspace.workspaceName} (${workspace.type})'),
                style: pw.TextStyle(font: bold, fontSize: 13),
                textDirection: direction,
              ),
            );
            widgets.add(pw.SizedBox(height: 4));
            if (workspace.cycles.isEmpty) {
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 8),
                  child: pw.Text(
                    shape(emptyLabel),
                    style: pw.TextStyle(font: regular, fontSize: 10),
                    textDirection: direction,
                  ),
                ),
              );
              continue;
            }
            for (final cycle in workspace.cycles) {
              final line = arabic
                  ? '${cycle.billingCycle}  الميزانية=${cycle.budgetAmount}  المصروف=${cycle.spentAmount}  الطلبات=${cycle.orderCount}'
                  : '${cycle.billingCycle}  budget=${cycle.budgetAmount}  spent=${cycle.spentAmount}  orders=${cycle.orderCount}';
              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 4),
                  child: pw.Text(
                    shape(line),
                    style: pw.TextStyle(font: regular, fontSize: 10),
                    textDirection: direction,
                  ),
                ),
              );
            }
            widgets.add(pw.SizedBox(height: 10));
          }

          return widgets;
        },
      ),
    );

    final bytes = await doc.save();
    return ReportFile(
      bytes: bytes,
      filename: 'report-${summary.from}-${summary.to}.pdf',
      mimeType: 'application/pdf',
    );
  }

  static bool _containsArabic(String value) {
    return RegExp(r'[\u0600-\u06FF]').hasMatch(value);
  }
}
