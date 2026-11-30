import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/empty_state.dart';

/// Pending Orders tab placeholder (unified list lands in a later ticket).
class PendingOrdersScreen extends StatelessWidget {
  const PendingOrdersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('pending.title'.tr())),
      body: EmptyState(
        icon: Icons.shopping_bag_outlined,
        title: 'common.comingSoon'.tr(),
        body: 'pending.emptyBody'.tr(),
      ),
    );
  }
}
