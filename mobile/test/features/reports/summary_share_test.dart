import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:my_workspace/core/l10n/app_locales.dart';
import 'package:my_workspace/core/theme/app_theme.dart';
import 'package:my_workspace/features/reports/data/share_plus_gateway.dart';
import 'package:my_workspace/features/reports/domain/report_models.dart';
import 'package:my_workspace/features/reports/domain/summary_share_snapshot.dart';
import 'package:my_workspace/features/reports/presentation/reports_controller.dart';
import 'package:my_workspace/features/reports/presentation/reports_screen.dart';
import 'package:my_workspace/features/reports/presentation/summary_share_card.dart';

import '../../helpers/fake_reports_repository.dart';
import '../../helpers/test_harness.dart';

Future<void> _loadShareCardFonts() async {
  final latin = FontLoader('IBMPlexSans')
    ..addFont(rootBundle.load('assets/fonts/IBMPlexSans-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/IBMPlexSans-Bold.ttf'));
  final arabic = FontLoader('IBMPlexSansArabic')
    ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf'));
  await Future.wait([latin.load(), arabic.load()]);
}

const _summary = ReportSummary(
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
      cycles: [
        ReportCycleRow(
          workspaceId: 'ws-2',
          workspaceName: 'Summer trip',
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

const _consumption = ConsumptionReport(
  billingCycle: '2026-11',
  items: [
    ConsumptionItem(
      name: 'Milk',
      quantityTotal: '6',
      spendTotal: '270.00',
      purchaseCount: 6,
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
    ),
    ConsumptionItem(
      name: 'Chicken',
      quantityTotal: '3.000',
      spendTotal: '570.00',
      purchaseCount: 3,
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
    ),
    ConsumptionItem(
      name: 'Rice',
      quantityTotal: '2',
      spendTotal: '90.00',
      purchaseCount: 1,
      workspaceId: 'ws-1',
      workspaceName: 'Groceries',
    ),
  ],
);

SummaryShareSnapshot _snapshot({
  required bool hideAmounts,
  required bool arabic,
}) {
  return SummaryShareSnapshot.fromReports(
    cycle: '2026-11',
    summary: _summary,
    consumption: _consumption,
    hideAmounts: hideAmounts,
    arabic: arabic,
  );
}

class _DiskAssetLoader extends AssetLoader {
  const _DiskAssetLoader();

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) {
    final file =
        File('$path/${locale.languageCode}-${locale.countryCode}.json');
    return Future.value(
      jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
    );
  }
}

Future<void> _pumpCard(
  WidgetTester tester, {
  required SummaryShareSnapshot snapshot,
  required Locale locale,
}) async {
  await tester.binding.setSurfaceSize(SummaryShareCard.logicalSize);
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
  });

  await tester.pumpWidget(
    EasyLocalization(
      supportedLocales: AppLocales.supported,
      path: AppLocales.translationsPath,
      assetLoader: const _DiskAssetLoader(),
      fallbackLocale: AppLocales.fallback,
      startLocale: locale,
      saveLocale: false,
      useOnlyLangCode: false,
      child: Builder(
        builder: (context) => MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates(context),
          supportedLocales: context.supportedLocales,
          theme: AppTheme.light(locale: locale, useGoogleFonts: false),
          home: Scaffold(
            body: Center(
              child: SummaryShareCard(key: const Key('summary-share-card'), snapshot: snapshot),
            ),
          ),
          builder: (context, child) => Directionality(
            textDirection: AppLocales.directionOf(locale),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
  await settle(tester);
}

void main() {
  setUpAll(() async {
    await initTestEnvironment();
    await _loadShareCardFonts();
  });

  test('snapshot ranks workspaces and top items with spend shares', () {
    final snapshot = _snapshot(hideAmounts: false, arabic: false);
    expect(snapshot.monthLabel, 'November 2026');
    expect(snapshot.totals.spentCents, 235000);
    expect(snapshot.totals.spentPercent, 39);
    expect(snapshot.workspaces.map((w) => w.name), ['Groceries', 'Summer trip']);
    expect(snapshot.workspaces.first.percentOfTotal, 66);
    expect(snapshot.workspaces.last.percentOfTotal, 34);
    expect(snapshot.topItems.map((i) => i.name), ['Chicken', 'Milk', 'Rice']);
    expect(snapshot.topItems.first.percentOfTotal, 61);
  });

  test('arabic snapshot uses Arabic month labels', () {
    final snapshot = _snapshot(hideAmounts: true, arabic: true);
    expect(snapshot.monthLabel, 'نوفمبر 2026');
    expect(snapshot.hideAmounts, isTrue);
    expect(snapshot.arabic, isTrue);
  });

  test('controller shares a PNG summary via the capture callback', () async {
    final repo = FakeReportsRepository(
      summaryResult: _summary,
      consumptionResult: _consumption,
    );
    final share = RecordingShareGateway();
    SummaryShareSnapshot? captured;
    final container = ProviderContainer(
      overrides: [
        reportsRepositoryProvider.overrideWithValue(repo),
        reportShareGatewayProvider.overrideWithValue(share),
        reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(reportsControllerProvider.notifier);
    await notifier.load();
    await notifier.shareSummary(
      hideAmounts: true,
      arabic: false,
      capture: (snapshot) async {
        captured = snapshot;
        return ReportFile(
          bytes: const [137, 80, 78, 71],
          filename: summaryShareFilename(snapshot.cycle, uniqueSuffix: 'test'),
          mimeType: 'image/png',
        );
      },
    );

    expect(captured?.hideAmounts, isTrue);
    expect(share.last?.mimeType, 'image/png');
    expect(share.last?.filename, 'bayt-summary-2026-11-test.png');
    expect(container.read(reportsControllerProvider).sharingSummary, isFalse);
    expect(container.read(reportsControllerProvider).exportError, isNull);
  });

  testWidgets('share summary action shares a PNG and respects hide amounts',
      (tester) async {
    final reports = FakeReportsRepository(
      summaryResult: _summary,
      consumptionResult: _consumption,
    );
    final share = RecordingShareGateway();
    SummaryShareSnapshot? captured;
    await pumpScreen(
      tester,
      const ReportsScreen(),
      reports: reports,
      share: share,
      extra: [
        reportClockProvider.overrideWithValue(() => DateTime(2026, 11, 30)),
        summaryShareCaptureProvider.overrideWithValue((snapshot) async {
          captured = snapshot;
          return ReportFile(
            bytes: const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A],
            filename:
                summaryShareFilename(snapshot.cycle, uniqueSuffix: 'widget'),
            mimeType: 'image/png',
          );
        }),
      ],
    );

    await tester.drag(find.byType(ListView), const Offset(0, -800));
    await settle(tester);

    expect(find.byKey(const Key('share-summary')), findsOneWidget);
    expect(find.byKey(const Key('hide-amounts')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('hide-amounts')));
    await tester.tap(find.byKey(const Key('hide-amounts')));
    await settle(tester);

    await tester.ensureVisible(find.byKey(const Key('share-summary')));
    await tester.tap(find.byKey(const Key('share-summary')));
    await settle(tester);

    expect(captured?.hideAmounts, isTrue);
    expect(captured?.cycle, '2026-11');
    expect(share.last?.mimeType, 'image/png');
    expect(share.last?.filename, 'bayt-summary-2026-11-widget.png');
    expect(share.last?.bytes, isNotEmpty);
    expect(share.last!.bytes[0], 0x89);
    expect(share.last!.bytes[1], 0x50);
  });

  testWidgets('English hide-amounts card shows no absolute money strings',
      (tester) async {
    await _pumpCard(
      tester,
      snapshot: _snapshot(hideAmounts: true, arabic: false),
      locale: AppLocales.english,
    );
    expect(find.text('2,350.00'), findsNothing);
    expect(find.text('1,550.00'), findsNothing);
    expect(find.text('6,000.00'), findsNothing);
    expect(find.textContaining('%'), findsWidgets);
  });

  testWidgets('summary share card golden — English with amounts', (tester) async {
    await _pumpCard(
      tester,
      snapshot: _snapshot(hideAmounts: false, arabic: false),
      locale: AppLocales.english,
    );
    await expectLater(
      find.byKey(const Key('summary-share-card')),
      matchesGoldenFile('goldens/summary_share_en_amounts.png'),
    );
  });

  testWidgets('summary share card golden — English hide amounts', (tester) async {
    await _pumpCard(
      tester,
      snapshot: _snapshot(hideAmounts: true, arabic: false),
      locale: AppLocales.english,
    );
    await expectLater(
      find.byKey(const Key('summary-share-card')),
      matchesGoldenFile('goldens/summary_share_en_hide_amounts.png'),
    );
  });

  testWidgets('summary share card golden — Arabic with amounts', (tester) async {
    await _pumpCard(
      tester,
      snapshot: _snapshot(hideAmounts: false, arabic: true),
      locale: AppLocales.arabic,
    );
    expect(
      Directionality.of(tester.element(find.byKey(const Key('summary-share-card')))),
      TextDirection.rtl,
    );
    expect(find.text('نوفمبر 2026'), findsOneWidget);
    expect(find.text('ملخص شهري'), findsOneWidget);
    await expectLater(
      find.byKey(const Key('summary-share-card')),
      matchesGoldenFile('goldens/summary_share_ar_amounts.png'),
    );
  });

  testWidgets('summary share card golden — Arabic hide amounts', (tester) async {
    await _pumpCard(
      tester,
      snapshot: _snapshot(hideAmounts: true, arabic: true),
      locale: AppLocales.arabic,
    );
    expect(find.textContaining('%'), findsWidgets);
    expect(find.text('2,350.00'), findsNothing);
    await expectLater(
      find.byKey(const Key('summary-share-card')),
      matchesGoldenFile('goldens/summary_share_ar_hide_amounts.png'),
    );
  });
}
