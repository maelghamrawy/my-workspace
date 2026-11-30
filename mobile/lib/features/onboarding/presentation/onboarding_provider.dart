import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/storage_providers.dart';

/// Whether the first-launch carousel has been completed or skipped.
class OnboardingSeenNotifier extends Notifier<bool> {
  @override
  bool build() => ref.read(prefsStoreProvider).onboardingSeen;

  Future<void> complete() async {
    state = true;
    await ref.read(prefsStoreProvider).setOnboardingSeen();
  }
}

final onboardingSeenProvider =
    NotifierProvider<OnboardingSeenNotifier, bool>(OnboardingSeenNotifier.new);
