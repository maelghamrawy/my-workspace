import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../supabase/supabase_provider.dart';
import 'supabase_realtime_service.dart';

final supabaseRealtimeServiceProvider =
    Provider<SupabaseRealtimeService?>((ref) {
  final client = ref.watch(supabaseClientProvider);
  if (client == null) return null;
  
  final service = SupabaseRealtimeService(client: client);
  ref.onDispose(service.dispose);
  
  return service;
});
