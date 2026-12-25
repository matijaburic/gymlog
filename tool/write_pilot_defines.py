#!/usr/bin/env python3
"""Write a validated, restricted Firebase client define file outside Git."""
import base64
import json
import os
import re
import sys
from pathlib import Path


def main():
    platform, output = sys.argv[1:]
    if platform not in {"android", "web"}:
        raise ValueError("Invalid platform")
    required = {
        "GYMLOG_BACKEND", "GYMLOG_FIREBASE_PROJECT_ID",
        "GYMLOG_FIREBASE_APP_ID", "GYMLOG_FIREBASE_SENDER_ID",
        "GYMLOG_FIREBASE_API_KEY",
    }
    if platform == "web":
        required.add("GYMLOG_FIREBASE_AUTH_DOMAIN")
    data = json.loads(os.environ["GYMLOG_PILOT_FIREBASE_JSON"])
    if not isinstance(data, dict) or set(data) != required:
        raise ValueError("Invalid configuration fields")
    if any(not isinstance(value, str) or not value.strip()
           or not value.isascii() or not value.isprintable()
           or value != value.strip() for value in data.values()):
        raise ValueError("Invalid configuration values")
    sender = data["GYMLOG_FIREBASE_SENDER_ID"]
    project = data["GYMLOG_FIREBASE_PROJECT_ID"]
    if (data["GYMLOG_BACKEND"] != "firebase"
            or not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", project)
            or project.startswith("demo-")
            or not re.fullmatch(r"[0-9]+", sender)
            or not re.fullmatch(
                r"1:" + sender + ":" + platform + r":[a-fA-F0-9]+",
                data["GYMLOG_FIREBASE_APP_ID"])
            or not re.fullmatch(r"AIza[A-Za-z0-9_-]+", data["GYMLOG_FIREBASE_API_KEY"])):
        raise ValueError("Invalid Firebase client configuration")
    if platform == "web" and data["GYMLOG_FIREBASE_AUTH_DOMAIN"] != project + ".firebaseapp.com":
        raise ValueError("Unexpected Firebase auth domain")
    # Mask individual identifiers and Flutter's encoded Dart defines in runner logs.
    if os.environ.get("GITHUB_ACTIONS") == "true":
        for key, value in data.items():
            encoded = base64.b64encode(f"{key}={value}".encode()).decode()
            print("::add-mask::" + value, flush=True)
            print("::add-mask::" + encoded, flush=True)
    # Exclusive creation; no values or exceptions containing them are logged.
    fd = os.open(Path(output), os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w") as handle:
        json.dump(data, handle, separators=(",", ":"))


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("Missing or invalid Firebase pilot client configuration.")
