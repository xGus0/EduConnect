#!/usr/bin/env python3
"""
EduConnect - Cloudflare Pages Deployment & Verification Script
Compiles Flutter Web, sets up SPA redirects/headers, and deploys to Cloudflare Pages.
"""

import os
import json
import re
import argparse
import shutil
import subprocess
import sys
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
APP_DIR = ROOT_DIR / "app"
WEB_DIR = APP_DIR / "web"
BUILD_WEB_DIR = APP_DIR / "build" / "web"

MAX_PAGES_ASSET_BYTES = 25 * 1024 * 1024  # 25 MiB official Cloudflare Pages asset limit


def validate_asset_limits(build_dir: Path) -> bool:
    oversized = []
    if build_dir.exists():
        for file_path in build_dir.rglob("*"):
            if file_path.is_file():
                size = file_path.stat().st_size
                if size > MAX_PAGES_ASSET_BYTES:
                    oversized.append((file_path.name, size))
    if oversized:
        print("[-] Deployment blocked: Cloudflare Pages limits individual static assets to 25 MiB.")
        for name, size in oversized:
            print(f"    - {name}: {size / (1024 * 1024):.2f} MiB exceeds 25 MiB limit.")
        print("    Large assets like APKs must be hosted on Cloudflare R2, GitHub Releases or dedicated storage.")
        return False
    return True


def prepare_version_metadata(build_dir, public_version, technical_version, build_number):
    target = build_dir / 'version.json'
    metadata = json.loads(target.read_text(encoding='utf-8'))
    if metadata.get('version') != technical_version or str(metadata.get('build_number')) != str(build_number):
        raise ValueError('Emitted web version does not match source build')
    metadata['version'] = public_version
    metadata['technical_version'] = technical_version
    target.write_text(json.dumps(metadata, separators=(',', ':')), encoding='utf-8')


def main():
    argparse.ArgumentParser(description=__doc__).parse_args()
    subprocess.run([sys.executable, str(ROOT_DIR / 'scripts/verify_version_contract.py')], check=True)
    print("[*] Building Flutter Web for Cloudflare Pages...")
    build_cmd = ["C:/Users/guspc/flutter/bin/flutter.bat", "build", "web", "--release", "--no-pub", "--no-web-resources-cdn"]
    res = subprocess.run(build_cmd, cwd=str(APP_DIR))
    if res.returncode != 0:
        print("[-] Flutter web build failed.")
        sys.exit(1)

    print("[+] Flutter Web build completed successfully.")
    source = (APP_DIR / 'lib/services/app_version.dart').read_text(encoding='utf-8')
    public = re.search(r"static const String current = '([^']+)';", source).group(1)
    technical = re.search(r"static const String technicalVersion = '([^']+)';", source).group(1)
    code = int(re.search(r'static const int buildNumber = ([0-9]+);', source).group(1))
    prepare_version_metadata(BUILD_WEB_DIR, public, technical, code)

    # Publish the separate staff app under /staff/, with public credentials only.
    staff_dir = ROOT_DIR / 'staff-portal'
    staff_env = os.environ.copy()
    staff_env['VITE_SUPABASE_URL'] = os.environ['VITE_SUPABASE_URL']
    staff_env['VITE_SUPABASE_ANON_KEY'] = os.environ['VITE_SUPABASE_ANON_KEY']
    subprocess.run(['node.exe', 'node_modules/typescript/bin/tsc', '--noEmit'],
                   cwd=str(staff_dir), check=True)
    subprocess.run(['node.exe', 'node_modules/vite/bin/vite.js', 'build', '--base=/staff/'],
                   cwd=str(staff_dir), env=staff_env, check=True)
    shutil.copytree(staff_dir / 'dist', BUILD_WEB_DIR / 'staff', dirs_exist_ok=True)

    # Ensure _redirects and _headers exist in build/web
    for file_name in ["_redirects", "_headers"]:
        src = WEB_DIR / file_name
        dst = BUILD_WEB_DIR / file_name
        if src.exists():
            shutil.copy2(src, dst)
            print(f"[+] Copied {file_name} to build/web/")

    prepare_cmd = [sys.executable, str(ROOT_DIR / "scripts" / "prepare_pwa.py"),
                   "--build-dir", str(BUILD_WEB_DIR)]
    res = subprocess.run(prepare_cmd, cwd=str(ROOT_DIR))
    if res.returncode != 0:
        print("[-] PWA preparation failed; nothing was uploaded.")
        sys.exit(res.returncode)

    # Stage lightweight public release manifest in web bundle if present (< 25 MiB)
    release_manifest = ROOT_DIR / "releases" / "manifest.json"
    if release_manifest.exists():
        target_manifest_dir = BUILD_WEB_DIR / "releases"
        target_manifest_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(release_manifest, target_manifest_dir / "manifest.json")
        print(f"[+] Staged public release manifest to {target_manifest_dir / 'manifest.json'}")

    # Enforce Cloudflare Pages static asset size limit (25 MiB)
    if not validate_asset_limits(BUILD_WEB_DIR):
        print("[-] Deployment cancelled due to asset size limit violation.")
        sys.exit(1)

    # Wrangler uses its OAuth login or explicitly supplied Pages API credentials.
    # An Argo Tunnel cert.pem is NOT a Pages credential and must never override it.
    env = os.environ.copy()

    print("[*] Deploying to Cloudflare Pages via Wrangler...")
    deploy_cmd = [
        "npx.cmd",
        "--yes",
        "wrangler",
        "pages",
        "deploy",
        str(BUILD_WEB_DIR),
        "--project-name",
        "educonnect",
        "--branch",
        "main",
        "--commit-dirty=true"
    ]
    res = subprocess.run(deploy_cmd, cwd=str(APP_DIR), env=env)
    if res.returncode != 0:
        print("[-] Wrangler deployment returned non-zero exit code.")
        sys.exit(res.returncode)

    print("[+] Deployment to Cloudflare Pages successful!")


if __name__ == "__main__":
    main()
