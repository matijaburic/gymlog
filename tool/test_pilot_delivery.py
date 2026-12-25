#!/usr/bin/env python3
"""Synthetic tests for pilot client configuration and artifact encryption."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

TOOL = Path(__file__).resolve().parent
VALID = {
    "GYMLOG_BACKEND": "firebase",
    "GYMLOG_FIREBASE_PROJECT_ID": "synthetic-pilot",
    "GYMLOG_FIREBASE_APP_ID": "1:123456:android:abcdef",
    "GYMLOG_FIREBASE_SENDER_ID": "123456",
    "GYMLOG_FIREBASE_API_KEY": "AIzaSyntheticOnlyNoRealConfig",
}
WEB = VALID | {
    "GYMLOG_FIREBASE_APP_ID": "1:123456:web:abcdef",
    "GYMLOG_FIREBASE_AUTH_DOMAIN": "synthetic-pilot.firebaseapp.com",
}


def run(*args, env=None, check=True):
    return subprocess.run(args, env=env, capture_output=True, check=check)


class PilotDeliveryTest(unittest.TestCase):
    def test_defines(self):
        cases = [
            ("android", VALID, True), ("web", WEB, True),
            ("android", WEB, False), ("web", VALID, False),
            ("android", VALID | {"private_key": "synthetic"}, False),
            ("android", VALID | {"GYMLOG_BACKEND": "local"}, False),
            ("android", VALID | {"GYMLOG_FIREBASE_PROJECT_ID": "demo-synthetic"}, False),
            ("android", VALID | {"GYMLOG_FIREBASE_SENDER_ID": "3"}, False),
            ("android", VALID | {"GYMLOG_FIREBASE_API_KEY": "\nsynthetic"}, False),
            ("web", WEB | {"GYMLOG_FIREBASE_AUTH_DOMAIN": "example.invalid"}, False),
            ("android", {k: v for k, v in VALID.items()
                         if k != "GYMLOG_FIREBASE_API_KEY"}, False),
        ]
        with tempfile.TemporaryDirectory() as directory:
            for number, (platform, data, valid) in enumerate(cases):
                with self.subTest(platform=platform, case=number):
                    output = Path(directory) / str(number)
                    env = os.environ | {
                        "GYMLOG_PILOT_FIREBASE_JSON": json.dumps(data),
                        "GITHUB_ACTIONS": "false",
                    }
                    result = run("python3", str(TOOL / "write_pilot_defines.py"),
                                 platform, str(output), env=env, check=False)
                    self.assertEqual(result.returncode == 0, valid)
                    self.assertEqual(output.exists(), valid)
                    self.assertNotIn(VALID["GYMLOG_FIREBASE_API_KEY"].encode(), result.stdout)
                    self.assertNotIn(VALID["GYMLOG_FIREBASE_API_KEY"].encode(), result.stderr)
                    if valid:
                        self.assertEqual(json.loads(output.read_text()), data)
                        self.assertEqual(output.stat().st_mode & 0o777, 0o600)
                        repeat = run("python3", str(TOOL / "write_pilot_defines.py"),
                                     platform, str(output), env=env, check=False)
                        self.assertNotEqual(repeat.returncode, 0)

    def test_encrypted_delivery(self):
        import base64

        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            def certificate(name):
                key, cert = root / (name + ".key"), root / (name + ".pem")
                run("openssl", "req", "-x509", "-newkey", "rsa:3072", "-nodes",
                    "-days", "1", "-subj", "/CN=Synthetic Pilot",
                    "-keyout", str(key), "-out", str(cert))
                return key, cert

            key, cert = certificate("recipient")
            wrong_key, wrong_cert = certificate("wrong")
            der = run("openssl", "x509", "-in", str(cert), "-outform", "DER").stdout
            env = os.environ | {
                "RUNNER_TEMP": directory,
                "GYMLOG_DELIVERY_CERT_B64": base64.b64encode(der).decode(),
            }
            source, encrypted, restored = (root / name for name in
                                           ("synthetic.apk", "encrypted.cms", "restored.apk"))
            source.write_bytes(b"Synthetic artifact; no live configuration.")
            def encrypt(output, extra=None, check=True):
                return run("bash", str(TOOL / "encrypt_pilot_artifact.sh"),
                           str(source), str(output), env=env | (extra or {}), check=check)

            def decrypt(inp, out, k, c):
                return run("openssl", "cms", "-decrypt", "-binary", "-inform", "DER",
                           "-in", str(inp), "-recip", str(c), "-inkey", str(k),
                           "-out", str(out), check=False)

            encrypt(encrypted)
            self.assertEqual(decrypt(encrypted, restored, key, cert).returncode, 0)
            self.assertEqual(restored.read_bytes(), source.read_bytes())
            self.assertNotEqual(decrypt(encrypted, root / "wrong.apk",
                                        wrong_key, wrong_cert).returncode, 0)
            tampered = root / "tampered.cms"
            content = bytearray(encrypted.read_bytes())
            content[-1] ^= 1
            tampered.write_bytes(content)
            self.assertNotEqual(decrypt(tampered, root / "tampered.apk",
                                        key, cert).returncode, 0)
            for value in ("", "invalid"):
                output = root / "invalid.cms"
                self.assertNotEqual(encrypt(output, {"GYMLOG_DELIVERY_CERT_B64": value},
                                            check=False).returncode, 0)
                self.assertFalse(output.exists())
            self.assertNotEqual(encrypt(encrypted, check=False).returncode, 0)


if __name__ == "__main__":
    unittest.main()
