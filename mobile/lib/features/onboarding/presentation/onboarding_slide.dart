import 'package:material_ui/material_ui.dart';

/// Static content of one carousel slide. Icon illustrations only — no photos.
class OnboardingSlide {
  const OnboardingSlide({
    required this.icon,
    required this.titleKey,
    required this.bodyKey,
  });

  final IconData icon;
  final String titleKey;
  final String bodyKey;

  static const List<OnboardingSlide> all = [
    OnboardingSlide(
      icon: Icons.shopping_basket_rounded,
      titleKey: 'onboarding.slide1Title',
      bodyKey: 'onboarding.slide1Body',
    ),
    OnboardingSlide(
      icon: Icons.inventory_2_rounded,
      titleKey: 'onboarding.slide2Title',
      bodyKey: 'onboarding.slide2Body',
    ),
    OnboardingSlide(
      icon: Icons.savings_rounded,
      titleKey: 'onboarding.slide3Title',
      bodyKey: 'onboarding.slide3Body',
    ),
  ];
}
