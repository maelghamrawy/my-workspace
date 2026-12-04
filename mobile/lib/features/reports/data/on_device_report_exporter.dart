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
    Future<ByteData> Function()? loadLatinRegularFont,
    Future<ByteData> Function()? loadLatinBoldFont,
  })  : _loadRegularFont = loadRegularFont ?? _defaultRegularFont,
        _loadBoldFont = loadBoldFont ?? _defaultBoldFont,
        _loadLatinRegularFont =
            loadLatinRegularFont ?? _defaultLatinRegularFont,
        _loadLatinBoldFont = loadLatinBoldFont ?? _defaultLatinBoldFont;

  final Future<ByteData> Function() _loadRegularFont;
  final Future<ByteData> Function() _loadBoldFont;
  final Future<ByteData> Function() _loadLatinRegularFont;
  final Future<ByteData> Function() _loadLatinBoldFont;

  static Future<ByteData> _defaultRegularFont() =>
      rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf');

  static Future<ByteData> _defaultBoldFont() =>
      rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf');

  static Future<ByteData> _defaultLatinRegularFont() =>
      rootBundle.load('assets/fonts/IBMPlexSans-Regular.ttf');

  static Future<ByteData> _defaultLatinBoldFont() =>
      rootBundle.load('assets/fonts/IBMPlexSans-Bold.ttf');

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

  /// PDF with embedded IBM Plex Sans Arabic (base) + IBM Plex Sans (Latin
  /// fallback). Passes **logical** Unicode only — the `pdf` package applies
  /// Arabic shaping / bidi when [pw.TextDirection.rtl] is set. Do not reverse
  /// strings manually.
  Future<ReportFile> exportPdf(
    ReportSummary summary, {
    bool arabic = false,
  }) async {
    final regularData = await _loadRegularFont();
    final boldData = await _loadBoldFont();
    final latinRegularData = await _loadLatinRegularFont();
    final latinBoldData = await _loadLatinBoldFont();

    final regular = pw.Font.ttf(regularData);
    final bold = pw.Font.ttf(boldData);
    final latinRegular = pw.Font.ttf(latinRegularData);
    final latinBold = pw.Font.ttf(latinBoldData);
    final fontFallback = <pw.Font>[latinRegular, latinBold];

    final direction =
        arabic ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final align =
        arabic ? pw.Alignment.centerRight : pw.Alignment.centerLeft;
    final textAlign = arabic ? pw.TextAlign.right : pw.TextAlign.left;

    final title = arabic ? 'التقرير الشهري' : 'Monthly Report';
    final emptyLabel = arabic
        ? '(لا توجد دورات مشتراة في النطاق)'
        : '(no purchased cycles in range)';

    // Localized headers matching the XLSX / Go export columns.
    final headers = arabic
        ? const [
            'المساحة',
            'النوع',
            'دورة الفوترة',
            'الميزانية',
            'المصروف',
            'الطلبات',
          ]
        : const [
            'Workspace',
            'Type',
            'Billing Cycle',
            'Budget',
            'Spent',
            'Order Count',
          ];

    final rows = <List<String>>[];
    for (final workspace in summary.workspaces) {
      if (workspace.cycles.isEmpty) {
        rows.add([
          workspace.workspaceName,
          workspace.type,
          '',
          '',
          '',
          emptyLabel,
        ]);
        continue;
      }
      for (final cycle in workspace.cycles) {
        rows.add([
          workspace.workspaceName,
          workspace.type,
          cycle.billingCycle,
          cycle.budgetAmount,
          cycle.spentAmount,
          '${cycle.orderCount}',
        ]);
      }
    }

    // Title/subject land in the PDF Info dict (plain ASCII) so tests can
    // assert RTL vs LTR layout and the embedded IBM Plex Sans Arabic font.
    final doc = pw.Document(
      title: arabic ? 'Bayt Monthly Report (RTL)' : 'Bayt Monthly Report (LTR)',
      author: 'Bayt',
      subject: 'IBMPlexSansArabic',
      theme: pw.ThemeData.withFont(
        base: regular,
        bold: bold,
        fontFallback: fontFallback,
      ),
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: direction,
        build: (context) {
          final titleStyle = pw.TextStyle(
            font: bold,
            fontFallback: fontFallback,
            fontSize: 18,
          );
          final bodyStyle = pw.TextStyle(
            font: regular,
            fontFallback: fontFallback,
            fontSize: 11,
          );

          // Mixed Arabic + YYYY-MM must not share one RTL run (hyphenated
          // dates would flip to MM-YYYY). Build the period as separate spans.
          final pw.Widget period = arabic
              ? pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.start,
                  children: [
                    pw.Text(
                      'من ',
                      style: bodyStyle,
                      textDirection: pw.TextDirection.rtl,
                    ),
                    pw.Text(
                      summary.from,
                      style: bodyStyle,
                      textDirection: pw.TextDirection.ltr,
                    ),
                    pw.Text(
                      ' إلى ',
                      style: bodyStyle,
                      textDirection: pw.TextDirection.rtl,
                    ),
                    pw.Text(
                      summary.to,
                      style: bodyStyle,
                      textDirection: pw.TextDirection.ltr,
                    ),
                  ],
                )
              : pw.Text(
                  'From ${summary.from} to ${summary.to}',
                  style: bodyStyle,
                  textDirection: direction,
                  textAlign: textAlign,
                );

          return [
            pw.Text(
              title,
              style: titleStyle,
              textDirection: direction,
              textAlign: textAlign,
            ),
            pw.SizedBox(height: 8),
            period,
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headers: headers,
              data: rows,
              headerDirection: direction,
              tableDirection: direction,
              headerAlignment: align,
              cellAlignment: align,
              headerStyle: pw.TextStyle(
                font: bold,
                fontFallback: fontFallback,
                fontSize: 10,
              ),
              cellStyle: pw.TextStyle(
                font: regular,
                fontFallback: fontFallback,
                fontSize: 9,
              ),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 4,
              ),
              border: pw.TableBorder.all(
                color: PdfColors.grey600,
                width: 0.5,
              ),
              headerDecoration: const pw.BoxDecoration(
                color: PdfColors.grey300,
              ),
            ),
          ];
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
}
