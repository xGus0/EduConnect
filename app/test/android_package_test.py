import pathlib
import unittest
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[1]
NS = '{http://schemas.android.com/apk/res/android}'


class AndroidPackageTest(unittest.TestCase):
    def test_main_manifest_grants_internet_to_release_app(self):
        root = ET.parse(ROOT / 'android/app/src/main/AndroidManifest.xml').getroot()
        permissions = [item.get(NS + 'name') for item in root.findall('uses-permission')]
        self.assertIn('android.permission.INTERNET', permissions)
        self.assertIn('android.permission.ACCESS_NETWORK_STATE', permissions)

    def test_web_branding_uses_supplied_png(self):
        base = ROOT.parent / 'assest essenciais' / 'Logo-Principal.png'
        self.assertEqual((ROOT / 'web/favicon.png').read_bytes(), base.read_bytes())
        for name in ('Icon-192.png', 'Icon-512.png', 'Icon-maskable-192.png', 'Icon-maskable-512.png'):
            content = (ROOT / 'web/icons' / name).read_bytes()
            self.assertGreater(len(content), 8000, name)

    def test_only_supplied_png_logos_are_packaged(self):
        assets = (ROOT / 'pubspec.yaml').read_text(encoding='utf-8')
        self.assertNotIn('assets/logo.svg', assets)
        self.assertNotIn('assets/logo_icon.png', assets)
        self.assertNotIn('assets/logo_icon_dark.png', assets)
        for old in ('logo.svg', 'logo_icon.png', 'logo_icon_dark.png'):
            self.assertFalse((ROOT / 'assets' / old).exists(), old)
        base = ROOT.parent / 'assest essenciais'
        self.assertEqual((base / 'Logo-Principal.png').read_bytes(),
                         (ROOT / 'assets/logo_primary.png').read_bytes())
        self.assertEqual((base / 'Logo-secundario).png').read_bytes(),
                         (ROOT / 'assets/logo_secondary.png').read_bytes())


if __name__ == '__main__':
    unittest.main()
