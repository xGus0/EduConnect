"""Deployment regressions. All subprocesses are isolated from the network."""
import base64
import importlib.util
import json
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "deploy_cloudflare_pages", ROOT / "scripts/deploy_cloudflare_pages.py"
)
deploy = importlib.util.module_from_spec(spec)
spec.loader.exec_module(deploy)


class CloudflareDeployTest(unittest.TestCase):
    def test_prepares_local_static_shell_before_upload(self):
        with (
            patch.object(deploy, "WEB_DIR", ROOT / "app/test/nonexistent-web"),
            patch.object(deploy.subprocess, "run", return_value=SimpleNamespace(returncode=0)) as run,
        ):
            deploy.main()
        commands = [call.args[0] for call in run.call_args_list]
        self.assertIn('--no-web-resources-cdn', commands[0])
        self.assertIn('prepare_pwa.py', ' '.join(commands[1]))
        self.assertIn('deploy', commands[2])

    def test_pages_credentials_are_not_replaced_with_tunnel_credentials(self):
        with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as directory:
            root = Path(directory)
            cert = root / "cert.pem"
            payload = base64.b64encode(json.dumps({
                "apiToken": "fixture-tunnel-token", "accountID": "fixture-tunnel-account"
            }).encode()).decode()
            cert.write_text(
                "-----BEGIN ARGO TUNNEL TOKEN-----\n" + payload
                + "\n-----END ARGO TUNNEL TOKEN-----", encoding="utf-8"
            )
            with (
                patch.object(deploy, "CERT_PEM", cert, create=True),
                patch.object(deploy, "WEB_DIR", root / "web"),
                patch.object(deploy, "BUILD_WEB_DIR", root / "build"),
                patch.dict(os.environ, {
                    "CLOUDFLARE_API_TOKEN": "fixture-pages-token",
                    "CLOUDFLARE_ACCOUNT_ID": "fixture-pages-account",
                }),
                patch.object(deploy.subprocess, "run", return_value=SimpleNamespace(returncode=0)) as run,
            ):
                deploy.main()
                environment = run.call_args.kwargs["env"]
                self.assertEqual(environment["CLOUDFLARE_API_TOKEN"], "fixture-pages-token")
                self.assertEqual(environment["CLOUDFLARE_ACCOUNT_ID"], "fixture-pages-account")


if __name__ == "__main__":
    unittest.main()
