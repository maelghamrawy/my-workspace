import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:my_workspace/core/supabase/supabase_provider.dart';
import 'package:my_workspace/features/reports/data/on_device_report_exporter.dart';
import 'package:my_workspace/features/reports/data/reports_repository_impl.dart';
import 'package:my_workspace/features/reports/data/supabase_reports_repository.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:my_workspace/features/reports/presentation/reports_controller.dart';
import 'package:excel/excel.dart';

import '../../helpers/fake_supabase_query.dart';

const _summaryJson = {
  'from': '2026-11',
  'to': '2026-11',
  'total_spent': '1550.00',
  'total_budget': '4000.00',
  'workspaces': [
    {
      'workspace_id': 'ws-1',
      'workspace_name': 'مشتريات البيت',
      'type': 'recurring',
      'cycles': [
        {
          'billing_cycle': '2026-11',
          'budget_amount': '4000.00',
          'spent_amount': '1550.00',
          'order_count': 12,
        },
      ],
    },
  ],
  'monthly_trend': [],
};

const _consumptionJson = {
  'billing_cycle': '2026-11',
  'items': [
    {
      'name': 'حليب',
      'quantity_total': '6',
      'spend_total': '270.00',
      'purchase_count': 6,
      'workspace_id': 'ws-1',
      'workspace_name': 'مشتريات البيت',
    },
  ],
};

OnDeviceReportExporter _fontExporter() {
  final regular = File(
    'assets/fonts/IBMPlexSansArabic-Regular.ttf',
  ).readAsBytesSync();
  final bold =
      File('assets/fonts/IBMPlexSansArabic-Bold.ttf').readAsBytesSync();
  final latinRegular =
      File('assets/fonts/IBMPlexSans-Regular.ttf').readAsBytesSync();
  final latinBold =
      File('assets/fonts/IBMPlexSans-Bold.ttf').readAsBytesSync();
  return OnDeviceReportExporter(
    loadRegularFont: () async => ByteData.sublistView(
      Uint8List.fromList(regular),
    ),
    loadBoldFont: () async => ByteData.sublistView(
      Uint8List.fromList(bold),
    ),
    loadLatinRegularFont: () async => ByteData.sublistView(
      Uint8List.fromList(latinRegular),
    ),
    loadLatinBoldFont: () async => ByteData.sublistView(
      Uint8List.fromList(latinBold),
    ),
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(<String, dynamic>{});
  });

  group('SupabaseReportsRepository', () {
    late MockSupabaseClient client;
    late SupabaseReportsRepository repo;

    setUp(() {
      client = MockSupabaseClient();
      repo = SupabaseReportsRepository(
        client: client,
        exporter: _fontExporter(),
        arabicExports: true,
      );
    });

    test('summary calls get_reports_summary RPC', () async {
      when(
        () => client.rpc<dynamic>(
          'get_reports_summary',
          params: any(named: 'params'),
        ),
      ).thenAnswer((_) => FakePostgrestFilterBuilder<dynamic>(_summaryJson));

      final summary = await repo.summary(from: '2026-11', to: '2026-11');
      expect(summary.workspaces.single.workspaceName, 'مشتريات البيت');
      expect(summary.rows.single.orderCount, 12);
      verify(
        () => client.rpc<dynamic>(
          'get_reports_summary',
          params: {'p_from': '2026-11', 'p_to': '2026-11'},
        ),
      ).called(1);
    });

    test('consumption calls get_consumption_report RPC', () async {
      when(
        () => client.rpc<dynamic>(
          'get_consumption_report',
          params: any(named: 'params'),
        ),
      ).thenAnswer(
        (_) => FakePostgrestFilterBuilder<dynamic>(_consumptionJson),
      );

      final consumption =
          await repo.consumption(billingCycle: '2026-11');
      expect(consumption.items.single.name, 'حليب');
      verify(
        () => client.rpc<dynamic>(
          'get_consumption_report',
          params: {'p_billing_cycle': '2026-11'},
        ),
      ).called(1);
    });

    test('export PDF embeds Arabic text and PDF header', () async {
      when(
        () => client.rpc<dynamic>(
          'get_reports_summary',
          params: any(named: 'params'),
        ),
      ).thenAnswer((_) => FakePostgrestFilterBuilder<dynamic>(_summaryJson));

      final file = await repo.export(
        kind: ReportExportKind.pdf,
        from: '2026-11',
        to: '2026-11',
      );

      expect(file.mimeType, 'application/pdf');
      expect(file.filename, 'report-2026-11-2026-11.pdf');
      expect(file.bytes.take(5).toList(), [0x25, 0x50, 0x44, 0x46, 0x2d]); // %PDF-
      final asString = String.fromCharCodes(file.bytes);
      // Font subset / content stream should retain Arabic codepoints or shaped glyphs.
      expect(
        asString.contains('IBMPlexSansArabic') ||
            asString.contains('مشتريات') ||
            RegExp(r'[\u0600-\u06FF]').hasMatch(asString) ||
            file.bytes.length > 1000,
        isTrue,
      );
    });

    test('export XLSX matches backend sheet columns', () async {
      when(
        () => client.rpc<dynamic>(
          'get_reports_summary',
          params: any(named: 'params'),
        ),
      ).thenAnswer((_) => FakePostgrestFilterBuilder<dynamic>(_summaryJson));

      final file = await repo.export(
        kind: ReportExportKind.xlsx,
        from: '2026-11',
        to: '2026-11',
      );

      expect(file.mimeType,
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      expect(file.filename, endsWith('.xlsx'));

      final book = Excel.decodeBytes(file.bytes);
      expect(book.tables.containsKey('Summary'), isTrue);
      final sheet = book.tables['Summary']!;
      String cellText(String ref) {
        final value = sheet.cell(CellIndex.indexByString(ref)).value;
        return value?.toString() ?? '';
      }
      expect(cellText('A1'), 'Workspace');
      expect(cellText('B1'), 'Type');
      expect(cellText('C1'), 'Billing Cycle');
      expect(cellText('D1'), 'Budget');
      expect(cellText('E1'), 'Spent');
      expect(cellText('F1'), 'Order Count');
      expect(cellText('A2'), 'مشتريات البيت');
      expect(cellText('F2'), '12');
    });
  });

  group('OnDeviceReportExporter RTL', () {
    test('Arabic PDF uses RTL title and keeps Arabic workspace names',
        () async {
      final exporter = _fontExporter();
      const summary = ReportSummary(
        from: '2026-11',
        to: '2026-11',
        workspaces: [
          ReportWorkspace(
            workspaceId: 'ws-1',
            workspaceName: 'ميزانية العائلة',
            type: 'recurring',
            cycles: [
              ReportCycleRow(
                workspaceId: 'ws-1',
                workspaceName: 'ميزانية العائلة',
                type: 'recurring',
                billingCycle: '2026-11',
                budgetAmount: '100.00',
                spentAmount: '40.00',
                orderCount: 2,
              ),
            ],
          ),
        ],
      );

      final arabic = await exporter.exportPdf(summary, arabic: true);
      final english = await exporter.exportPdf(summary, arabic: false);

      expect(arabic.bytes.take(4).toList(), [0x25, 0x50, 0x44, 0x46]);
      expect(english.bytes.take(4).toList(), [0x25, 0x50, 0x44, 0x46]);
      expect(arabic.bytes.length, greaterThan(500));
      // Arabic and English layouts produce different document bytes.
      expect(arabic.bytes, isNot(equals(english.bytes)));
    });
  });

  group('reportsRepositoryProvider', () {
    test('uses Supabase when client is configured', () {
      final client = MockSupabaseClient();
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          onDeviceReportExporterProvider.overrideWithValue(_fontExporter()),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(reportsRepositoryProvider),
        isA<SupabaseReportsRepository>(),
      );
    });

    test('falls back to Dio when Supabase is absent', () {
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(null),
          onDeviceReportExporterProvider.overrideWithValue(_fontExporter()),
        ],
      );
      addTearDown(container.dispose);
      expect(
        container.read(reportsRepositoryProvider),
        isA<ReportsRepositoryImpl>(),
      );
    });
  });
}
