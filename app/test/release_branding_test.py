import pathlib
import unittest

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parents[1]
SOURCE = Image.open(ROOT.parent / 'assest essenciais' / 'Logo-Principal.png').convert('RGBA')


class ReleaseBrandingTest(unittest.TestCase):
    def test_android_launcher_icons_derive_from_supplied_png(self):
        # Compare the complete raster result, not just the colors or silhouette.
        for density, size in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96),
                              ('xxhdpi', 144), ('xxxhdpi', 192)]:
            with self.subTest(density=density):
                canvas = Image.new('RGBA', (size, size), '#0A1030')
                art_size = round(size * 0.88)
                art = SOURCE.resize((art_size, art_size), Image.Resampling.LANCZOS)
                canvas.alpha_composite(art, ((size - art_size)//2, (size - art_size)//2))
                path = ROOT / 'android/app/src/main/res' / f'mipmap-{density}' / 'ic_launcher.png'
                actual = Image.open(path).convert('RGBA')
                self.assertEqual(actual.size, canvas.size)
                self.assertEqual(actual.tobytes(), canvas.tobytes())


if __name__ == '__main__':
    unittest.main()
