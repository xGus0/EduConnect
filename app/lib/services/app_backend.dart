import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_config.dart';

/// Minimal Supabase initialization and realtime notice access.
/// Authorization is exclusively enforced by Supabase Auth + RLS policies.
class AppBackend {
  AppBackend._();

  static bool _initialized = false;
  static bool get initialized => _initialized;
  static SupabaseClient get client => Supabase.instance.client;

  static Future<void> initialize() async {
    if (!SupabaseConfig.isConfigured || _initialized) return;
    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
    );
    _initialized = true;
  }

  /// Subscribe to notices visible to the current user under table RLS.
  /// Requires public.notices with an RLS SELECT policy and Realtime enabled.
  static Stream<List<Map<String, dynamic>>> watchNotices() {
    if (!initialized) return const Stream.empty();
    return client
        .from('notices')
        .stream(primaryKey: ['id'])
        .order('created_at', ascending: false);
  }
}
