import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/features/reports/data/on_device_report_exporter.dart';
import 'package:my_workspace/features/reports/data/share_plus_gateway.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:pdf/src/pdf/font/bidi_utils.dart' as pdf_bidi;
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
  final latinRegular =
      File('assets/fonts/IBMPlexSans-Regular.ttf').readAsBytesSync();
  final latinBold =
      File('assets/fonts/IBMPlexSans-Bold.ttf').readAsBytesSync();
  expect(regular.length, greaterThan(10 * 1024));
  expect(bold.length, greaterThan(10 * 1024));
  expect(latinRegular.length, greaterThan(10 * 1024));
  expect(latinBold.length, greaterThan(10 * 1024));
  // TrueType sfnt version 0x00010000
  expect(regular.take(4).toList(), [0x00, 0x01, 0x00, 0x00]);
  expect(bold.take(4).toList(), [0x00, 0x01, 0x00, 0x00]);
  return OnDeviceReportExporter(
    loadRegularFont: () async =>
        ByteData.sublistView(Uint8List.fromList(regular)),
    loadBoldFont: () async => ByteData.sublistView(Uint8List.fromList(bold)),
    loadLatinRegularFont: () async =>
        ByteData.sublistView(Uint8List.fromList(latinRegular)),
    loadLatinBoldFont: () async =>
        ByteData.sublistView(Uint8List.fromList(latinBold)),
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

/// Extracts text with poppler's `pdftotext` when available (CI / local with
/// poppler-utils). Returns null when the tool is missing so tests degrade.
Future<String?> _pdftotext(List<int> pdfBytes) async {
  final pdftotext = await Process.run('which', ['pdftotext']);
  if (pdftotext.exitCode != 0) return null;

  final dir = await Directory.systemTemp.createTemp('bayt-pdf-text-');
  try {
    final pdfPath = '${dir.path}/report.pdf';
    await File(pdfPath).writeAsBytes(pdfBytes);
    final result = await Process.run('pdftotext', ['-layout', pdfPath, '-']);
    if (result.exitCode != 0) return null;
    return result.stdout as String;
  } finally {
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

/// Renders the first PDF page to a PNG via `pdftoppm` when available.
Future<File?> _pdftoppmFirstPage(List<int> pdfBytes, String outPrefix) async {
  final pdftoppm = await Process.run('which', ['pdftoppm']);
  if (pdftoppm.exitCode != 0) return null;

  final dir = await Directory.systemTemp.createTemp('bayt-pdf-png-');
  final pdfPath = '${dir.path}/report.pdf';
  await File(pdfPath).writeAsBytes(pdfBytes);
  final result = await Process.run('pdftoppm', [
    '-png',
    '-r',
    '150',
    '-f',
    '1',
    '-l',
    '1',
    pdfPath,
    '${dir.path}/$outPrefix',
  ]);
  if (result.exitCode != 0) return null;
  final page = File('${dir.path}/$outPrefix-1.png');
  if (!page.existsSync()) return null;
  return page;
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
        'IBMPlexSans-Regular.ttf',
        'IBMPlexSans-Bold.ttf',
      ]) {
        final file = File('assets/fonts/$name');
        expect(file.existsSync(), isTrue, reason: name);
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(100000), reason: name);
        expect(bytes.take(4).toList(), [0x00, 0x01, 0x00, 0x00], reason: name);
      }
      expect(
        ascii.decode(
          File('assets/fonts/IBMPlexSansArabic-Regular.ttf').readAsBytesSync(),
          allowInvalid: true,
        ),
        contains('IBM Plex Sans Arabic'),
      );
      expect(
        ascii.decode(
          File('assets/fonts/IBMPlexSans-Regular.ttf').readAsBytesSync(),
          allowInvalid: true,
        ),
        contains('IBM Plex Sans'),
      );
    });

    testWidgets('fonts are loadable from the asset bundle', (tester) async {
      final regular =
          await rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf');
      final bold =
          await rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf');
      final latin =
          await rootBundle.load('assets/fonts/IBMPlexSans-Regular.ttf');
      expect(regular.lengthInBytes, greaterThan(100000));
      expect(bold.lengthInBytes, greaterThan(100000));
      expect(latin.lengthInBytes, greaterThan(100000));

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
      // No legacy key=value body layout.
      expect(text, isNot(contains('الميزانية=')));
      expect(text, isNot(contains('budget=')));
    });

    test(
      'Arabic PDF text layer has shaped title in logical order (not double-reversed)',
      () async {
        const title = 'التقرير الشهري';
        final once = pdf_bidi.logicalToVisual(title);
        final twice = pdf_bidi.logicalToVisual(once);
        expect(once, isNot(equals(twice)));

        final file = await exporter.exportPdf(_arabicSummary, arabic: true);
        final extracted = await _pdftotext(file.bytes);
        expect(
          extracted,
          isNotNull,
          reason: 'pdftotext (poppler-utils) is required for this assertion',
        );

        // Poppler wraps RTL runs in bidi isolates; strip them for matching.
        final cleaned = extracted!.replaceAll(RegExp(r'[\u202A-\u202E]'), '');

        // Double-applying logicalToVisual was the production bug (title rendered
        // as reversed/unjoined glyphs like يرهشلا ريرقتلا). That twice-shaped
        // sequence must not appear in the text layer.
        expect(cleaned, isNot(contains(twice)));
        expect(cleaned, isNot(contains('ﻳﺮﻫﺸﻼ')));
        expect(cleaned, isNot(contains('ﺭﻳﺮﻗﺘﻼ')));

        // pdftotext emits Arabic presentation forms in logical reading order.
        // These joined forms are what a correct single-pass shape produces for
        // "التقرير الشهري" / table headers (and would be missing under the bug).
        expect(cleaned, contains('ﺍﻟﺘﻘﺮﻳﺮ'));
        expect(cleaned, contains('ﺍﻟﺸﻬﺮﻱ'));
        expect(cleaned, contains('ﺍﻟﻤﺴﺎﺣﺔ'));
        expect(cleaned, contains('ﺍﻟﻤﻴﺰﺍﻧﻴﺔ'));
        expect(cleaned, contains('ﺍﻟﻤﺼﺮﻭﻑ'));
        expect(cleaned, contains('ﺍﻟﻄﻠﺒﺎﺕ'));
        expect(cleaned, contains('ﻣﺸﺘﺮﻳﺎﺕ'));
        expect(cleaned, contains('2026-11'));
        expect(cleaned, contains('4000.00'));
        // Dates must stay year-month (not flipped to 11-2026 by RTL bidi).
        expect(cleaned, isNot(contains('11-2026')));
      },
    );

    test('English PDF text layer keeps LTR table headers and values', () async {
      final file = await exporter.exportPdf(_englishSummary, arabic: false);
      final extracted = await _pdftotext(file.bytes);
      expect(extracted, isNotNull);
      expect(extracted, contains('Monthly Report'));
      expect(extracted, contains('Workspace'));
      expect(extracted, contains('Order Count'));
      expect(extracted, contains('Groceries'));
      expect(extracted, contains('4000.00'));
      expect(extracted, isNot(contains('budget=')));
    });

    test('pdftoppm renders Arabic and English first pages', () async {
      final arabic = await exporter.exportPdf(_arabicSummary, arabic: true);
      final english = await exporter.exportPdf(_englishSummary, arabic: false);

      final arPng = await _pdftoppmFirstPage(arabic.bytes, 'ar');
      final enPng = await _pdftoppmFirstPage(english.bytes, 'en');
      expect(arPng, isNotNull, reason: 'pdftoppm required for visual render');
      expect(enPng, isNotNull);
      expect(arPng!.lengthSync(), greaterThan(5 * 1024));
      expect(enPng!.lengthSync(), greaterThan(5 * 1024));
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
    test('writes into a unique bayt-share subdirectory then shares that path',
        () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('bayt-report-share-');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });

      ShareParams? captured;
      final gateway = SharePlusReportGateway(
        temporaryDirectory: () async => tempRoot,
        shareSessionId: () => 'session-pdf',
        // Keep the file around so PDF/Excel consumers can still read it.
        cleanupDelay: const Duration(hours: 1),
        scheduleCleanup: (_, _) {},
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

      final expectedPath =
          '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}session-pdf/report-2026-11-2026-11.pdf';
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
        shareSessionId: () => 'session-evil',
        scheduleCleanup: (_, _) {},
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
        File(
          '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}session-evil/dir_.._evil.pdf',
        ).existsSync(),
        isTrue,
      );
    });

    test('schedules delayed cleanup of the per-share directory after share',
        () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('bayt-report-share-');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });

      final pending = <Future<void> Function()>[];
      final gateway = SharePlusReportGateway(
        temporaryDirectory: () async => tempRoot,
        shareSessionId: () => 'session-cleanup',
        cleanupDelay: const Duration(seconds: 30),
        scheduleCleanup: (delay, action) {
          expect(delay, const Duration(seconds: 30));
          pending.add(action);
        },
        share: (_) async {},
      );

      await gateway.share(
        const ReportFile(
          bytes: [1],
          filename: 'bayt-summary-2026-11-unique.png',
          mimeType: 'image/png',
        ),
      );

      final shareDir = Directory(
        '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}session-cleanup',
      );
      expect(shareDir.existsSync(), isTrue);
      expect(pending, hasLength(1));

      await pending.single();
      expect(shareDir.existsSync(), isFalse);
    });

    test('sweeps only aged bayt-share dirs and loose bayt-summary PNGs',
        () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('bayt-report-share-');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });

      final now = DateTime(2026, 12, 5, 12, 0, 0);
      final staleDir = Directory(
        '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}old',
      );
      final freshDir = Directory(
        '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}fresh',
      );
      await staleDir.create();
      await freshDir.create();
      await File('${staleDir.path}/old.png').writeAsBytes([1]);
      await File('${freshDir.path}/fresh.png').writeAsBytes([1]);
      final staleLoose = File('${tempRoot.path}/bayt-summary-2026-10.png');
      final freshLoose = File('${tempRoot.path}/bayt-summary-2026-11-fresh.png');
      await staleLoose.writeAsBytes([2]);
      await freshLoose.writeAsBytes([2]);
      final keep = File('${tempRoot.path}/unrelated.tmp');
      await keep.writeAsBytes([3]);

      Future<DateTime> modifiedAt(FileSystemEntity entity) async {
        if (entity.path == staleDir.path || entity.path == staleLoose.path) {
          return now.subtract(const Duration(minutes: 15));
        }
        if (entity.path == freshDir.path || entity.path == freshLoose.path) {
          return now.subtract(const Duration(minutes: 1));
        }
        return now;
      }

      final gateway = SharePlusReportGateway(
        temporaryDirectory: () async => tempRoot,
        shareSessionId: () => 'session-new',
        clock: () => now,
        staleThreshold: const Duration(minutes: 10),
        modifiedAt: modifiedAt,
        scheduleCleanup: (_, _) {},
        share: (_) async {},
      );

      await gateway.share(
        const ReportFile(
          bytes: [4],
          filename: 'report.pdf',
          mimeType: 'application/pdf',
        ),
      );

      expect(staleDir.existsSync(), isFalse);
      expect(staleLoose.existsSync(), isFalse);
      expect(freshDir.existsSync(), isTrue);
      expect(freshLoose.existsSync(), isTrue);
      expect(keep.existsSync(), isTrue);
      expect(
        File(
          '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}session-new/report.pdf',
        ).existsSync(),
        isTrue,
      );
    });

    test('sweep never deletes the current session directory', () async {
      final tempRoot =
          await Directory.systemTemp.createTemp('bayt-report-share-');
      addTearDown(() async {
        if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      });

      final now = DateTime(2026, 12, 5, 12, 0, 0);
      final current = Directory(
        '${tempRoot.path}/${SharePlusReportGateway.shareDirPrefix}session-current',
      );
      await current.create();
      await File('${current.path}/keep.png').writeAsBytes([1]);

      final gateway = SharePlusReportGateway(
        temporaryDirectory: () async => tempRoot,
        shareSessionId: () => 'session-current',
        clock: () => now,
        staleThreshold: const Duration(minutes: 10),
        // Even if mtime looks ancient, the excluded session must survive.
        modifiedAt: (_) async => now.subtract(const Duration(hours: 2)),
        scheduleCleanup: (_, _) {},
        share: (_) async {},
      );

      await gateway.share(
        const ReportFile(
          bytes: [9],
          filename: 'report.pdf',
          mimeType: 'application/pdf',
        ),
      );

      expect(current.existsSync(), isTrue);
      expect(File('${current.path}/report.pdf').existsSync(), isTrue);
    });

    test('summaryShareFilename embeds cycle and a unique suffix', () {
      expect(
        summaryShareFilename('2026-11', uniqueSuffix: 'abc'),
        'bayt-summary-2026-11-abc.png',
      );
      expect(
        summaryShareFilename('2026-11', uniqueSuffix: '1'),
        isNot(equals(summaryShareFilename('2026-11', uniqueSuffix: '2'))),
      );
      expect(
        summaryShareFilename('2026-11'),
        matches(RegExp(r'^bayt-summary-2026-11-\d+\.png$')),
      );
    });
  });
}
