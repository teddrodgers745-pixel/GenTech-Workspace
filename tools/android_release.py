#!/usr/bin/env python3
"""Verify a Workspace upgrade or sign a trusted CI build offline."""
import argparse
from dataclasses import dataclass
import os
from pathlib import Path
import re
import subprocess
import tempfile


@dataclass(frozen=True)
class Apk:
    version: int
    certificate: str


def inspect(path: Path) -> Apk:
    certs = subprocess.check_output(
        ["apksigner", "verify", "--print-certs", path], text=True)
    digests = re.findall(
        r"^Signer #\d+ certificate SHA-256 digest: ([0-9a-f]{64})$", certs, re.M)
    if len(digests) != 1:
        raise ValueError("Expected exactly one verified signer")
    info = subprocess.check_output(["aapt", "dump", "badging", path], text=True)
    match = re.match(
        r"package: name='app\.gentech\.workspace' versionCode='(\d+)'", info)
    if not match:
        raise ValueError("Unexpected application ID or missing versionCode")
    return Apk(int(match[1]), digests[0])


def verify_upgrade(previous: Apk, candidate: Apk) -> None:
    if previous.certificate != candidate.certificate:
        raise ValueError("Signing certificates differ. Keep the existing installation.")
    if candidate.version <= previous.version:
        raise ValueError("versionCode must increase")


def sign(args: argparse.Namespace) -> Apk:
    source = inspect(args.source)
    previous = inspect(args.previous) if args.previous else None
    if previous and source.version <= previous.version:
        raise ValueError("versionCode must increase")
    if args.output.exists():
        raise ValueError("Output already exists")
    with tempfile.TemporaryDirectory(dir=args.output.parent) as directory:
        staged = Path(directory) / "signed.apk"
        # apksigner prompts for passwords. Never put passwords in arguments.
        subprocess.run(["apksigner", "sign", "--ks", args.keystore,
                        "--ks-key-alias", args.alias, "--v4-signing-enabled", "false",
                        "--out", staged, args.source], check=True)
        result = inspect(staged)
        if result.version != source.version:
            raise ValueError("Version changed during signing")
        if previous:
            verify_upgrade(previous, result)
        elif result.certificate != args.first_certificate.lower().replace(":", ""):
            raise ValueError("Unexpected initial certificate")
        if result.certificate == source.certificate:
            raise ValueError("Expected a separate release signer")
        # No overwrite, even if another build finished during signing.
        os.link(staged, args.output)
        return result


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("check")
    check.add_argument("previous", type=Path)
    check.add_argument("candidate", type=Path)
    release = commands.add_parser("sign")
    release.add_argument("source", type=Path)
    release.add_argument("output", type=Path)
    release.add_argument("--keystore", type=Path, required=True)
    release.add_argument("--alias", required=True)
    baseline = release.add_mutually_exclusive_group(required=True)
    baseline.add_argument("--previous", type=Path)
    baseline.add_argument("--first-certificate", metavar="SHA256")
    args = parser.parse_args()
    try:
        if args.command == "check":
            result = inspect(args.candidate)
            verify_upgrade(inspect(args.previous), result)
        else:
            result = sign(args)
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"Release blocked: {error}\n")
    print(f"Verified app.gentech.workspace versionCode={result.version} "
          f"certificate SHA-256={result.certificate}")


if __name__ == "__main__":
    main()
