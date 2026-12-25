import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class ActivationExpiryTest(unittest.TestCase):
    def test_new_invites_last_one_day_but_keep_lockout(self):
        migration = ROOT / 'supabase/migrations/20261001090000_24h_activation_expiry.sql'
        sql = migration.read_text(encoding='utf-8').lower()
        self.assertIn("clock_timestamp() + interval '24 hours'", sql)
        self.assertIn('app_private.four_digit_code()', sql)
        self.assertIn("v_admin.role <> 'admin'", sql)
        self.assertIn('to service_role', sql)
        self.assertNotIn("set activation_failures = 0 where", sql)
        template = (ROOT / 'supabase/templates/invite.html').read_text(encoding='utf-8')
        self.assertIn('24 horas', template)
        edge = (ROOT / 'supabase/functions/educonnect-auth/index.ts').read_text(encoding='utf-8')
        self.assertIn('24 horas', edge)


if __name__ == '__main__':
    unittest.main()
