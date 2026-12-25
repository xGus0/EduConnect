/// Public Supabase client configuration. This publishable key is intended for
/// client apps; enforce all authorization with database RLS and server code.
class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
  );
  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static bool get isConfigured =>
      url.startsWith('https://') && publishableKey.startsWith('sb_publishable_');
}
