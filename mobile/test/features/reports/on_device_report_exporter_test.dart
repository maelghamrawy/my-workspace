import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/features/reports/data/on_device_report_exporter.dart';
import 'package:my_workspace/features/reports/data/share_plus_gateway.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:share_plus/share_plus.dart';

const _englishSummary = ReportSummary(
  from: '2026-11',
  to: '2026-11',
  workspaces: [
    ReportWorkspace(
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
      type: 'recurring',
      cycles: [
        ReportCycleRow(
          workspaceId: 'ws-1',
          workspaceName: 'Groceries',
          type: 'recurring',
          billingCycle: '2026-11',
          budgetAmount: '4000.00',
          spentAmount: '1550.00',
          orderCount: 12,
        ),
      ],
    ),
    ReportWorkspace(
      workspaceId: 'ws-2',
      workspaceName: 'Summer trip',
      type: 'one_time',
      cycles: [],
    ),
  ],
);

const _arabicSummary = ReportSummary(
  from: '2026-11',
  to: '2026-11',
  workspaces: [
    ReportWorkspace(
      workspaceId: 'ws-1',
      workspaceName: 'مشتريات البيت',
      type: 'recurring',
      cycles: [
        ReportCycleRow(
          workspaceId: 'ws-1',
          workspaceName: 'مشتريات البيت',
          type: 'recurring',
          billingCycle: '2026-11',
          budgetAmount: '4000.00',
          spentAmount: '1550.00',
          orderCount: 12,
        ),
      ],
    ),
    ReportWorkspace(
      workspaceId: 'ws-2',
      workspaceName: 'رحلة العيد',
      type: 'one_time',
      cycles: [
        ReportCycleRow(
          workspaceId: 'ws-2',
          workspaceName: 'رحلة العيد',
          type: 'one_time',
          billingCycle: '2026-11',
          budgetAmount: '2000.00',
          spentAmount: '800.00',
          orderCount: 5,
        ),
      ],
    ),
  ],
);

OnDeviceReportExporter _exporterFromDiskFonts() {
  final regular =
      File('assets/fonts/IBMPlexSansArabic-Regular.ttf').readAsBytesSync();
  final bold =
      File('assets/fonts/IBMPlexSansArabic-Bold.ttf').readAsBytesSync();
  expect(regular.length, greaterThan(10 * 1024));
  expect(bold.length, greaterThan(10 * 1024));
  // TrueType sfnt version 0x00010000
  expect(regular.take(4).toList(), [0x00, 0x01, 0x00, 0x00]);
  expect(bold.take(4).toList(), [0x00, 0x01, 0x00, 0x00]);
  return OnDeviceReportExporter(
    loadRegularFont: () async =>
        ByteData.sublistView(Uint8List.fromList(regular)),
    loadBoldFont: () async => ByteData.sublistView(Uint8List.fromList(bold)),
  );
}

String _pdfAsLatin1(List<int> bytes) => latin1.decode(bytes, allowInvalid: true);

void _assertValidPdf(ReportFile file) {
  expect(file.mimeType, 'application/pdf');
  expect(file.filename, endsWith('.pdf'));
  expect(file.bytes.length, greaterThan(1000));
  expect(file.bytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2d]); // %PDF-
  final text = _pdfAsLatin1(file.bytes);
  expect(text, contains('%%EOF'));
  expect(text, contains('IBMPlexSansArabic'));
}

void _assertXlsxMatchesGoColumns(
  ReportFile file, {
  required List<List<String>> expectedRows,
}) {
  expect(
    file.mimeType,
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  );
  expect(file.filename, endsWith('.xlsx'));

  final book = Excel.decodeBytes(file.bytes);
  expect(book.tables.keys, contains('Summary'));
  final sheet = book.tables['Summary']!;

  String cellText(String ref) {
    final value = sheet.cell(CellIndex.indexByString(ref)).value;
    return value?.toString() ?? '';
  }

  const headers = [
    'Workspace',
    'Type',
    'Billing Cycle',
    'Budget',
    'Spent',
    'Order Count',
  ];
  for (var i = 0; i < headers.length; i++) {
    expect(cellText('${String.fromCharCode(65 + i)}1'), headers[i]);
  }

  for (var r = 0; r < expectedRows.length; r++) {
    final row = expectedRows[r];
    for (var c = 0; c < row.length; c++) {
      if (row[c].isEmpty) continue;
      expect(
        cellText('${String.fromCharCode(65 + c)}${r + 2}'),
        row[c],
        reason: 'row ${r + 2} col ${c + 1}',
      );
    }
  }
}

void main() {
  late OnDeviceReportExporter exporter;

  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    exporter = _exporterFromDiskFonts();
  });

  group('IBM Plex Sans Arabic font assets', () {
    test('ttf files are real non-empty fonts on disk', () {
      for (final name in [
        'IBMPlexSansArabic-Regular.ttf',
        'IBMPlexSansArabic-Bold.ttf',
      ]) {
        final file = File('assets/fonts/$name');
        expect(file.existsSync(), isTrue, reason: name);
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(100000), reason: name);
        expect(bytes.take(4).toList(), [0x00, 0x01, 0x00, 0x00], reason: name);
        expect(
          ascii.decode(bytes, allowInvalid: true),
          contains('IBM Plex Sans Arabic'),
          reason: name,
        );
      }
    });

    testWidgets('fonts are loadable from the asset bundle', (tester) async {
      final regular =
          await rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf');
      final bold =
          await rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf');
      expect(regular.lengthInBytes, greaterThan(100000));
      expect(bold.lengthInBytes, greaterThan(100000));

      // Default exporter path uses rootBundle — must succeed in a Flutter binding.
      final fromAssets = OnDeviceReportExporter();
      final pdf = await fromAssets.exportPdf(_arabicSummary, arabic: true);
      _assertValidPdf(pdf);
    });
  });

  group('OnDeviceReportExporter PDF', () {
    test('English PDF is valid with embedded IBM Plex Sans Arabic', () async {
      final file = await exporter.exportPdf(_englishSummary, arabic: false);
      _assertValidPdf(file);
      final text = _pdfAsLatin1(file.bytes);
      // Info /Title escapes parentheses: "Bayt Monthly Report \(LTR\)"
      expect(text, contains(r'Bayt Monthly Report \(LTR\)'));
      expect(text, isNot(contains(r'Bayt Monthly Report \(RTL\)')));
      expect(text, contains('/BaseFont/IBMPlexSansArabic'));
      expect(file.filename, 'report-2026-11-2026-11.pdf');
    });

    test('Arabic PDF is valid, embeds font, and marks RTL layout', () async {
      final file = await exporter.exportPdf(_arabicSummary, arabic: true);
      _assertValidPdf(file);
      final text = _pdfAsLatin1(file.bytes);
      expect(text, contains(r'Bayt Monthly Report \(RTL\)'));
      expect(text, contains('/BaseFont/IBMPlexSansArabic'));
      expect(text, contains('/Subject(IBMPlexSansArabic)'));
      // Arabic vs English documents must differ (RTL direction + Arabic copy).
      final english =
          await exporter.exportPdf(_arabicSummary, arabic: false);
      expect(file.bytes, isNot(equals(english.bytes)));
      expect(_pdfAsLatin1(english.bytes), contains(r'Bayt Monthly Report \(LTR\)'));
    });
  });

  group('OnDeviceReportExporter XLSX', () {
    test('English sheet matches Go export columns and values', () async {
      final file = await exporter.exportXlsx(_englishSummary);
      _assertXlsxMatchesGoColumns(
        file,
        expectedRows: const [
          ['Groceries', 'recurring', '2026-11', '4000.00', '1550.00', '12'],
          // Empty-cycle one_time still emits Workspace + Type (Go parity).
          ['Summer trip', 'one_time', '', '', '', ''],
        ],
      );
    });

    test('Arabic workspace names round-trip through excel decode', () async {
      final file = await exporter.exportXlsx(_arabicSummary);
      _assertXlsxMatchesGoColumns(
        file,
        expectedRows: const [
          ['مشتريات البيت', 'recurring', '2026-11', '4000.00', '1550.00', '12'],
          ['رحلة العيد', 'one_time', '2026-11', '2000.00', '800.00', '5'],
        ],
      );
    });
  });

  group('SharePlusReportGateway', () {
    test('writes a temp file then invokes share with that path', () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('bayt-report-share-');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });

      ShareParams? captured;
      final gateway = SharePlusReportGateway(
        temporaryDirectory: () async => tempRoot,
        share: (params) async {
          captured = params;
        },
      );

      const file = ReportFile(
        bytes: [1, 2, 3, 4, 5],
        filename: 'report-2026-11-2026-11.pdf',
        mimeType: 'application/pdf',
      );
      await gateway.share(file);

      final expectedPath = '${tempRoot.path}/report-2026-11-2026-11.pdf';
      expect(File(expectedPath).existsSync(), isTrue);
      expect(File(expectedPath).readAsBytesSync(), [1, 2, 3, 4, 5]);

      expect(captured, isNotNull);
      expect(captured!.files, isNotNull);
      expect(captured!.files, hasLength(1));
      expect(captured!.files!.single.path, expectedPath);
      expect(captured!.files!.single.mimeType, 'application/pdf');
      expect(captured!.fileNameOverrides, ['report-2026-11-2026-11.pdf']);
    });

    test('sanitizes path separators in the filename', () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('bayt-report-share-');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });

      ShareParams? captured;
      final gateway = SharePlusReportGateway(
        temporaryDirectory: () async => tempRoot,
        share: (params) async {
          captured = params;
        },
      );

      await gateway.share(
        const ReportFile(
          bytes: [9],
          filename: 'dir/../evil.pdf',
          mimeType: 'application/pdf',
        ),
      );

      expect(captured!.files!.single.name, 'dir_.._evil.pdf');
      expect(
        File('${tempRoot.path}/dir_.._evil.pdf').existsSync(),
        isTrue,
      );
    });
  });
}
