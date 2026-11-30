import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/brand_logo.dart';

/// Shown while the session is being resolved from stored tokens.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: BrandLogo()));
  }
}
