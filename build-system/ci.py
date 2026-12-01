#!/usr/bin/env python3
"""Prepare an unsigned, independently identified build and inspect its device IPA."""

import argparse
from datetime import datetime, timedelta
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import subprocess
import tempfile
import zipfile


BUNDLE_ID = "org.eddy0644.localclient"
TEAM_ID = "EDDY000001"
SOURCE_ROOT = Path(__file__).resolve().parents[1]


def prepare_profiles(output):
    # rules_apple requires device profile artifacts even with signing disabled. Reuse the
    # official fake-profile templates with our identity, never an Apple signing identity.
    destination = output / "codesigning"
    (destination / "profiles").mkdir(parents=True, exist_ok=True)
    (destination / "certs").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory() as temporary:
        key = Path(temporary) / "key.pem"
        certificate = Path(temporary) / "certificate.pem"
        subprocess.run([
            "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
            "-subj", "/CN=Unsigned Build Placeholder", "-days", "1",
            "-keyout", str(key), "-out", str(certificate),
        ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        certificate_der = subprocess.check_output([
            "openssl", "x509", "-in", str(certificate), "-outform", "der",
        ])
        templates = SOURCE_ROOT / "build-system/fake-codesigning/profiles"
        for template in sorted(templates.glob("*.mobileprovision")):
            data = subprocess.check_output([
                "openssl", "smime", "-verify", "-noverify", "-inform", "der",
                "-in", str(template),
            ], stderr=subprocess.DEVNULL)
            profile = plistlib.loads(data)
            original_team = profile["TeamIdentifier"][0]
            profile["DeveloperCertificates"] = [certificate_der]
            profile["CreationDate"] = datetime.utcnow()
            profile["ExpirationDate"] = datetime.utcnow() + timedelta(days=1)
            profile["Name"] = "Unsigned Build Placeholder"
            data = plistlib.dumps(profile).replace(
                b"ph.telegra.Telegraph", BUNDLE_ID.encode()
            ).replace(original_team.encode(), TEAM_ID.encode())
            subprocess.run([
                "openssl", "smime", "-sign", "-nodetach", "-outform", "der",
                "-signer", str(certificate), "-inkey", str(key),
                "-out", str(destination / "profiles" / template.name),
            ], input=data, check=True)


def configure():
    api_id = os.environ["TELEGRAM_API_ID"]
    api_hash = os.environ["TELEGRAM_API_HASH"]
    if not api_id.isdecimal() or int(api_id) <= 0:
        raise ValueError("TELEGRAM_API_ID must be a positive integer")
    if re.fullmatch(r"[0-9a-fA-F]{32}", api_hash) is None:
        raise ValueError("TELEGRAM_API_HASH must contain 32 hexadecimal characters")

    output = Path("build-input")
    output.mkdir(exist_ok=True)
    configuration = {
        "bundle_id": BUNDLE_ID,
        "api_id": api_id,
        "api_hash": api_hash,
        "team_id": TEAM_ID,
        "is_internal_build": "false",
        "is_appstore_build": "false",
        "appstore_id": "0",
        "app_specific_url_scheme": "localclient",
        "premium_iap_product_id": "",
        "enable_siri": False,
        "enable_icloud": False,
    }
    configuration_path = output / "ci-configuration.json"
    configuration_path.touch(mode=0o600, exist_ok=True)
    configuration_path.write_text(json.dumps(configuration))
    prepare_profiles(output)
    cache = Path.home() / "Library/Caches/telegram-bazel-repository"
    cache.mkdir(parents=True, exist_ok=True)
    (output / "ci.bazelrc").write_text(
        "build --jobs=2\n"
        "build --features=disable_legacy_signing\n"
        f"common --repository_cache={cache}\n"
    )
    print("Prepared unsigned device configuration")


def package(source, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
    # Placeholder profiles are build inputs, not valid signing material for installation.
    subprocess.run([
        "zip", "-d", str(destination), "Payload/*/embedded.mobileprovision",
    ], check=True)
    verify(destination)


def verify(path):
    with zipfile.ZipFile(path) as archive:
        root = "Payload/Telegram.app/"
        info = plistlib.loads(archive.read(root + "Info.plist"))
        if info["CFBundleIdentifier"] != BUNDLE_ID:
            raise ValueError("Unexpected application identifier")
        executable = info["CFBundleExecutable"]
        with archive.open(root + executable) as binary:
            header = binary.read(32)
            magic, cpu, _, _, command_count, command_size, _, _ = struct.unpack("<8I", header)
            if magic != 0xFEEDFACF or cpu != 0x0100000C:
                raise ValueError("Expected a 64-bit ARM device executable")
            commands = binary.read(command_size)
        offset = 0
        platform = None
        for _ in range(command_count):
            command, size = struct.unpack_from("<II", commands, offset)
            if size < 8 or offset + size > len(commands):
                raise ValueError("Invalid Mach-O load command")
            if command == 0x32:  # LC_BUILD_VERSION: iOS=2, iOS Simulator=7.
                platform = struct.unpack_from("<I", commands, offset + 8)[0]
            offset += size
        if platform != 2:
            raise ValueError("Expected an iOS device build, not a simulator build")
        if any(name.endswith("embedded.mobileprovision") for name in archive.namelist()):
            raise ValueError("Unsigned distribution must not contain a provisioning profile")
        if root + "_CodeSignature/CodeResources" in archive.namelist():
            raise ValueError("Expected an unsigned application bundle")

    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    path.with_suffix(".ipa.sha256").write_text(f"{digest.hexdigest()}  {path.name}\n")
    metadata = {
        "commit": os.environ.get("GITHUB_SHA"),
        "run": os.environ.get("GITHUB_RUN_ID"),
        "bundle_id": info["CFBundleIdentifier"],
        "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"],
        "architecture": "arm64",
        "platform": "iOS device",
        "signed": False,
        "sha256": digest.hexdigest(),
    }
    path.with_suffix(".build.json").write_text(json.dumps(metadata, indent=2) + "\n")
    print(json.dumps(metadata, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("configure")
    packaging = commands.add_parser("package")
    packaging.add_argument("source", type=Path)
    packaging.add_argument("destination", type=Path)
    verification = commands.add_parser("verify")
    verification.add_argument("ipa", type=Path)
    arguments = parser.parse_args()
    if arguments.command == "configure":
        configure()
    elif arguments.command == "package":
        package(arguments.source, arguments.destination)
    else:
        verify(arguments.ipa)
