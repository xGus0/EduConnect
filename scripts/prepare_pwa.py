"""Prepare a Flutter JS release for same-origin, static-shell-only offline use.

Run AFTER flutter build web --release --no-web-resources-cdn.
No credentials, backend fetches, deployment, or third-party Python packages.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TOP_LEVEL = {
    'index.html', 'flutter_bootstrap.js', 'flutter.js', 'main.dart.js',
    'manifest.json', 'favicon.png', 'version.json', 'web_update.js',
}
ASSET_EXTENSIONS = {'.json', '.bin', '.ttf', '.otf', '.woff', '.woff2',
                    '.png', '.jpg', '.jpeg', '.webp', '.svg', '.frag'}
RENDERERS = {
    'canvaskit/canvaskit.js', 'canvaskit/canvaskit.wasm',
    'canvaskit/chromium/canvaskit.js', 'canvaskit/chromium/canvaskit.wasm',
}


def static_asset(path: Path, build: Path) -> bool:
    relative = path.relative_to(build)
    name = relative.as_posix()
    if any(part.startswith('.') for part in relative.parts):
        return False
    if name in TOP_LEVEL or name in RENDERERS:
        return True
    if relative.parts[0] == 'assets':
        return path.suffix.lower() in ASSET_EXTENSIONS or name == 'assets/NOTICES'
    return relative.parts[0] == 'icons' and path.suffix.lower() == '.png'


def prepare(build: Path) -> dict:
    resources = []
    for path in sorted(build.rglob('*')):
        if path.is_file() and static_asset(path, build):
            content = path.read_bytes()
            resources.append({
                'url': path.relative_to(build).as_posix(),
                'integrity': 'sha256-' + base64.b64encode(hashlib.sha256(content).digest()).decode('ascii'),
                'bytes': len(content),
            })
    manifest = json.dumps(resources, sort_keys=True, separators=(',', ':'))
    build_id = hashlib.sha256(manifest.encode('utf-8')).hexdigest()[:24]
    template = (ROOT / 'app' / 'web' / 'sw.js').read_text(encoding='utf-8')
    worker = template.replace('__EDUCONNECT_BUILD_ID__', build_id).replace(
        '__EDUCONNECT_RESOURCES__', json.dumps(resources, separators=(',', ':')))
    (build / 'sw.js').write_text(worker, encoding='utf-8', newline='\n')
    # Flutter emits an unregister/reload worker at this legacy URL. Replace it
    # too: old installations may still check this URL before loading our new JS.
    (build / 'flutter_service_worker.js').write_text(worker, encoding='utf-8', newline='\n')
    report = {'build_id': build_id, 'resources': resources,
              'cache_bytes': sum(item['bytes'] for item in resources)}
    (build / 'pwa-build.json').write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    return report


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--build-dir', type=Path, default=ROOT / 'app' / 'build' / 'web')
    args = parser.parse_args()
    report = prepare(args.build_dir.resolve())
    print(json.dumps({'build_dir': str(args.build_dir.resolve()), 'build_id': report['build_id'],
                      'resources': len(report['resources']), 'cache_bytes': report['cache_bytes']}))


if __name__ == '__main__':
    main()
