import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Provides the initialized [SupabaseClient], or `null` when Supabase was not
/// configured (for example in unit/widget tests or local builds without
/// `SUPABASE_URL` / `SUPABASE_ANON_KEY`).
final supabaseClientProvider = Provider<SupabaseClient?>((ref) => null);
