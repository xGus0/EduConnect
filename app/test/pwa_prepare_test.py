"""PWA preparation regressions; stdlib only, never contacts a backend."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
PREPARE = ROOT / 'scripts' / 'prepare_pwa.py'


class PreparePwaTests(unittest.TestCase):
    def test_static_responses_forbid_transforms_and_require_revalidation(self):
        from fnmatch import fnmatchcase
        rules = {}
        route = None
        for line in (ROOT / 'app/web/_headers').read_text(encoding='utf-8').splitlines():
            if line.startswith('/'):
                route = line.strip()
                rules[route] = {}
            elif line.strip() and not line.lstrip().startswith('#'):
                name, value = line.strip().split(':', 1)
                rules[route][name.lower()] = value.strip()
        for path in ['/', '/activate', '/index.html', '/sw.js',
                     '/flutter_service_worker.js', '/flutter_bootstrap.js',
                     '/main.dart.js', '/manifest.json', '/icons/Icon-512.png']:
            values = [headers.get('cache-control', '') for pattern, headers in rules.items()
                      if fnmatchcase(path, pattern)]
            directives = {part.strip() for value in values for part in value.split(',')}
            self.assertIn('no-transform', directives, path + ': CDN must preserve integrity-checked bytes')
            self.assertIn('no-cache', directives, path + ': shared URLs must revalidate after deploy')

    def test_bootstrap_registers_only_the_prepared_worker(self):
        bootstrap = ROOT / 'app/web/flutter_bootstrap.js'
        self.assertTrue(bootstrap.is_file(), 'Missing explicit PWA registration')
        content = bootstrap.read_text(encoding='utf-8')
        self.assertIn('{{flutter_js}}', content)
        self.assertIn('{{flutter_build_config}}', content)
        self.assertIn("register('sw.js'", content)
        self.assertIn("updateViaCache: 'none'", content)
        self.assertNotIn('serviceWorkerSettings', content)

    def test_install_metadata_has_unambiguous_identity_and_language(self):
        manifest = json.loads((ROOT / 'app/web/manifest.json').read_text(encoding='utf-8'))
        self.assertEqual(manifest.get('id'), './')
        self.assertEqual(manifest.get('scope'), './')
        self.assertEqual(manifest.get('lang'), 'pt-BR')
        index = (ROOT / 'app/web/index.html').read_text(encoding='utf-8')
        self.assertIn('<html lang="pt-BR">', index)
        self.assertIn('<title>EduConnect</title>', index)
        self.assertEqual(index.count('name="apple-mobile-web-app-title"'), 1)
        self.assertEqual(index.count('rel="apple-touch-icon"'), 1)

    def test_build_gets_versioned_worker_and_static_allowlist(self):
        self.assertTrue(PREPARE.is_file(), 'Missing offline build preparation')
        with tempfile.TemporaryDirectory(prefix='educonnect-pwa-') as tmp:
            build = Path(tmp)
            files = {
                'index.html': '<html lang="pt-BR"><body>Local test shell</body></html>',
                'flutter_bootstrap.js': '_flutter.buildConfig={"useLocalCanvasKit":true};',
                'flutter.js': '// local loader',
                'main.dart.js': '// local test entrypoint',
                'manifest.json': json.dumps({'name': 'EduConnect'}),
                'favicon.png': 'test-static-icon',
                'assets/FontManifest.json': json.dumps([
                    {'family': 'Roboto', 'fonts': [{'asset': 'fonts/fallback/Roboto-Regular.ttf'}]}
                ]),
                'assets/fonts/fallback/Roboto-Regular.ttf': 'test-static-font',
                'assets/AssetManifest.bin.json': '{}',
                'canvaskit/canvaskit.js': '// local renderer',
                'canvaskit/canvaskit.wasm': 'test-static-renderer',
                'canvaskit/canvaskit.js.symbols': 'not runtime',
                'flutter_service_worker.js': 'self.registration.unregister();',
                'api/private.json': 'not a build asset',
                '.env': 'not a build asset',
            }
            for name, content in files.items():
                target = build / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(content, encoding='utf-8')
            result = subprocess.run([sys.executable, str(PREPARE), '--build-dir', str(build)],
                                    text=True, capture_output=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            report = json.loads((build / 'pwa-build.json').read_text(encoding='utf-8'))
            paths = {item['url'] for item in report['resources']}
            self.assertIn('index.html', paths)
            self.assertIn('main.dart.js', paths)
            self.assertIn('canvaskit/canvaskit.wasm', paths)
            self.assertIn('assets/fonts/fallback/Roboto-Regular.ttf', paths)
            self.assertNotIn('api/private.json', paths)
            self.assertNotIn('.env', paths)
            self.assertNotIn('flutter_service_worker.js', paths)
            self.assertNotIn('canvaskit/canvaskit.js.symbols', paths)
            self.assertTrue(all(item['integrity'].startswith('sha256-') for item in report['resources']))
            worker = (build / 'sw.js').read_text(encoding='utf-8')
            self.assertIn(report['build_id'], worker)
            self.assertNotIn('unregister()', worker)
            self.assertEqual(worker, (build / 'flutter_service_worker.js').read_text(encoding='utf-8'))
            # Preparation is deterministic; writing its metadata does not change the version.
            subprocess.run([sys.executable, str(PREPARE), '--build-dir', str(build)], check=True, capture_output=True)
            self.assertEqual(report, json.loads((build / 'pwa-build.json').read_text(encoding='utf-8')))


if __name__ == '__main__':
    unittest.main(verbosity=2)
