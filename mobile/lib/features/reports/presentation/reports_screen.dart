import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/empty_state.dart';

/// Reports tab placeholder (summary charts land in a later ticket).
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('reports.title'.tr())),
      body: EmptyState(
        icon: Icons.bar_chart_rounded,
        title: 'common.comingSoon'.tr(),
        body: 'reports.emptyBody'.tr(),
      ),
    );
  }
}
