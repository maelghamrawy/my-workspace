import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_workspace/core/theme/app_theme.dart';

Set<String> _flattenKeys(dynamic node, [String prefix = '']) {
  final keys = <String>{};
  if (node is Map) {
    for (final entry in node.entries) {
      final next = prefix.isEmpty ? '${entry.key}' : '$prefix.${entry.key}';
      if (entry.value is Map) {
        keys.addAll(_flattenKeys(entry.value, next));
      } else {
        keys.add(next);
      }
    }
  }
  return keys;
}

void main() {
  test('en-US and ar-EG translation keys are in parity (0 missing)', () {
    final en = jsonDecode(
      File('assets/translations/en-US.json').readAsStringSync(),
    );
    final ar = jsonDecode(
      File('assets/translations/ar-EG.json').readAsStringSync(),
    );
    final enKeys = _flattenKeys(en);
    final arKeys = _flattenKeys(ar);

    expect(
      enKeys.difference(arKeys),
      isEmpty,
      reason: 'Missing Arabic keys: ${enKeys.difference(arKeys)}',
    );
    expect(
      arKeys.difference(enKeys),
      isEmpty,
      reason: 'Missing English keys: ${arKeys.difference(enKeys)}',
    );
    expect(enKeys.length, greaterThan(0));
  });

  test('light and dark themes are both defined', () {
    expect(AppTheme.lightColorScheme.brightness.name, 'light');
    expect(AppTheme.darkColorScheme.brightness.name, 'dark');
    expect(
      AppTheme.light(useGoogleFonts: false).brightness.name,
      'light',
    );
    expect(
      AppTheme.dark(useGoogleFonts: false).brightness.name,
      'dark',
    );
  });
}
