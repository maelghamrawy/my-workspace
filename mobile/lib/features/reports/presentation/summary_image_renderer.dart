import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/app_locales.dart';
import '../../../core/theme/app_theme.dart';
import '../data/share_plus_gateway.dart';
import '../domain/report_models.dart';
import '../domain/summary_share_snapshot.dart';
import 'summary_share_card.dart';

/// Renders [SummaryShareCard] off-screen and returns a PNG [ReportFile].
///
/// No network upload — bytes stay on-device until the system share sheet.
Future<ReportFile> captureSummaryShareCard(
  BuildContext context,
  SummaryShareSnapshot snapshot, {
  double pixelRatio = 3,
}) async {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) {
    throw StateError('No Overlay found to render the summary share card.');
  }

  final boundaryKey = GlobalKey();
  final locale = snapshot.arabic ? AppLocales.arabic : AppLocales.english;

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (overlayContext) {
      return Positioned(
        left: -10000,
        top: 0,
        child: Material(
          type: MaterialType.transparency,
          child: Theme(
            data: AppTheme.light(locale: locale, useGoogleFonts: false),
            child: Directionality(
              textDirection:
                  snapshot.arabic ? TextDirection.rtl : TextDirection.ltr,
              child: RepaintBoundary(
                key: boundaryKey,
                child: SummaryShareCard(snapshot: snapshot),
              ),
            ),
          ),
        ),
      );
    },
  );

  overlay.insert(entry);
  await _waitForFrame();
  await _waitForFrame();

  try {
    final boundary =
        boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      throw StateError('Summary share card failed to layout.');
    }
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) {
      throw StateError('Summary share card PNG encode failed.');
    }
    return ReportFile(
      bytes: bytes.buffer.asUint8List(),
      filename: summaryShareFilename(snapshot.cycle),
      mimeType: 'image/png',
    );
  } finally {
    entry.remove();
  }
}

Future<void> _waitForFrame() {
  final completer = Completer<void>();
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!completer.isCompleted) completer.complete();
  });
  return completer.future;
}
