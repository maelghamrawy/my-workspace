import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

/// Rebuilds every descendant once the new locale's translations are loaded.
///
/// `'key'.tr()` reads a static catalog and does not subscribe widgets to
/// locale changes, and cached route widgets are not rebuilt by a plain parent
/// rebuild. `Localizations` notifies its dependents only after the delegates
/// have loaded, so marking the subtree dirty at that moment re-runs every
/// `build` with the fresh catalog while keeping widget state.
class LocaleRebuilder extends StatefulWidget {
  const LocaleRebuilder({required this.child, super.key});

  final Widget child;

  @override
  State<LocaleRebuilder> createState() => _LocaleRebuilderState();
}

class _LocaleRebuilderState extends State<LocaleRebuilder> {
  Locale? _locale;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final locale = Localizations.localeOf(context);
    if (_locale != null && _locale != locale) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) (context as Element).visitChildren(_markDirty);
      });
    }
    _locale = locale;
  }

  static void _markDirty(Element element) {
    element.markNeedsBuild();
    element.visitChildren(_markDirty);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
