import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'prefs_store.dart';
import 'token_store.dart';

/// Must be overridden in `main()` with the loaded [PrefsStore].
final prefsStoreProvider = Provider<PrefsStore>(
  (ref) => throw UnimplementedError('prefsStoreProvider must be overridden'),
);

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());
