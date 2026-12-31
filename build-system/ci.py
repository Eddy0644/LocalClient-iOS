#!/usr/bin/env python3
"""Package a grouped TrollStore app or a standalone app for local distribution signing."""

import argparse
from datetime import datetime, timedelta
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import plistlib
import re
import shutil
import stat
import struct
import subprocess
import tempfile
import zipfile


BUNDLE_ID = "org.eddy0644.localclient"
DIRECT_ID = BUNDLE_ID + ".direct"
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
    print("Prepared device configuration without an Apple signing identity")


def bundle_entitlements(bundle_id):
    if bundle_id != BUNDLE_ID and not bundle_id.startswith(BUNDLE_ID + "."):
        raise ValueError(f"Unexpected application identifier: {bundle_id}")
    # Keep this fork sandboxed. TrollStore preserves these claims, but cannot infer
    # Telegram's shared container from an unsigned executable or from Info.plist.
    entitlements = {
        "application-identifier": f"{TEAM_ID}.{bundle_id}",
        "com.apple.developer.team-identifier": TEAM_ID,
        "com.apple.security.application-groups": [f"group.{BUNDLE_ID}"],
        "keychain-access-groups": [f"{TEAM_ID}.{bundle_id}", f"group.{BUNDLE_ID}"],
        "get-task-allow": False,
    }
    if bundle_id == BUNDLE_ID:
        entitlements["aps-environment"] = "production"
    return entitlements


def extract_app(archive, destination):
    seen = set()
    for member in archive.infolist():
        path = PurePosixPath(member.filename)
        if (member.filename in seen or path.is_absolute() or ".." in path.parts
                or "\\" in member.filename or stat.S_ISLNK(member.external_attr >> 16)
                or not (path == PurePosixPath("Payload")
                        or path.is_relative_to("Payload/Telegram.app"))):
            raise ValueError(f"Unexpected archive member: {member.filename}")
        seen.add(member.filename)
    archive.extractall(destination)
    for member in archive.infolist():
        mode = (member.external_attr >> 16) & 0o777
        (destination / member.filename).chmod(mode or (0o755 if member.is_dir() else 0o644))


def _prepare_standalone(app, *, simulator=False):
    # Only touch the extracted staging copy. No extension can access the private data directory.
    info_path = app / "Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    if info["CFBundleIdentifier"] != BUNDLE_ID:
        raise ValueError("Unexpected application identifier")
    info["LocalClientStandalone"] = True
    # A simulator uses its linked App ID. A device signer assigns the final ID at signing.
    if not simulator:
        info["CFBundleIdentifier"] = DIRECT_ID
        if "BGTaskSchedulerPermittedIdentifiers" in info:
            info["BGTaskSchedulerPermittedIdentifiers"] = [
                identifier.replace(BUNDLE_ID + ".", DIRECT_ID + ".", 1)
                for identifier in info["BGTaskSchedulerPermittedIdentifiers"]
            ]
        for item in info.get("CFBundleURLTypes", []):
            if "CFBundleURLName" in item:
                item["CFBundleURLName"] = item["CFBundleURLName"].replace(BUNDLE_ID, DIRECT_ID, 1)
    info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    if (app / "PlugIns").is_dir():
        shutil.rmtree(app / "PlugIns")


def _stage_app(source, staging, *, standalone, simulator=False):
    with zipfile.ZipFile(source) as archive:
        extract_app(archive, staging)
    app = staging / "Payload/Telegram.app"
    if standalone:
        _prepare_standalone(app, simulator=simulator)
    # These are Bazel inputs, not valid Apple provisioning profiles.
    for profile in app.rglob("embedded.mobileprovision"):
        profile.unlink()
    signing = ["/usr/bin/codesign", "--force", "--sign", "-", "--timestamp=none"]
    # Sign inside-out, without --deep signing or granting app entitlements to libraries.
    libraries = list(app.rglob("*.dylib")) + list(app.rglob("*.framework"))
    for library in sorted(libraries, key=lambda path: len(path.parts), reverse=True):
        subprocess.run(signing + [str(library)], check=True)
    bundles = sorted(app.rglob("*.appex"), key=lambda path: len(path.parts), reverse=True) + [app]
    entitlements_path = staging / "entitlements.plist"
    for bundle in bundles:
        if simulator:
            # The host is macOS: device claims such as get-task-allow cannot be signed here.
            subprocess.run(signing + [str(bundle)], check=True)
            continue
        info = plistlib.loads((bundle / "Info.plist").read_bytes())
        # The user's signer supplies the actual App ID, prefix and profile. Never carry over
        # TrollStore's synthetic team, push entitlement or shared Keychain group to Direct.
        claims = {"get-task-allow": False} if standalone else bundle_entitlements(info["CFBundleIdentifier"])
        entitlements_path.write_bytes(plistlib.dumps(claims))
        subprocess.run(signing + ["--generate-entitlement-der", "--entitlements", str(entitlements_path), str(bundle)], check=True)
    subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    return app


def package(source, destination, *, standalone=False):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as temporary:
        staging = Path(temporary)
        _stage_app(source, staging, standalone=standalone)
        destination.unlink(missing_ok=True)
        subprocess.run(["zip", "-q", "-r", str(destination.resolve()), "Payload"], cwd=staging, check=True)

    metadata = verify(destination, standalone=standalone)
    metadata.update(commit=os.environ.get("GITHUB_SHA"), run=os.environ.get("GITHUB_RUN_ID"))
    destination.with_suffix(".ipa.sha256").write_text(f"{metadata['sha256']}  {destination.name}\n")
    destination.with_suffix(".build.json").write_text(json.dumps(metadata, indent=2) + "\n")


def inspect_macho(binary):
    header = binary.read(32)
    if len(header) != 32:
        raise ValueError("Truncated Mach-O header")
    magic, cpu, _, _, command_count, command_size, _, _ = struct.unpack("<8I", header)
    if magic != 0xFEEDFACF or cpu != 0x0100000C:
        raise ValueError("Expected a 64-bit ARM device executable")
    commands = binary.read(command_size)
    offset = 0
    platform = minimum_os = signature = None
    for _ in range(command_count):
        if offset + 8 > len(commands):
            raise ValueError("Truncated Mach-O load commands")
        command, size = struct.unpack_from("<II", commands, offset)
        if size < 8 or offset + size > len(commands):
            raise ValueError("Invalid Mach-O load command")
        if command == 0x32 and size >= 24:  # LC_BUILD_VERSION
            platform, minimum_os = struct.unpack_from("<II", commands, offset + 8)
        elif command == 0x1D and size >= 16:  # LC_CODE_SIGNATURE
            signature = struct.unpack_from("<II", commands, offset + 8)
        elif command == 0x2C and size >= 24:  # LC_ENCRYPTION_INFO_64
            if struct.unpack_from("<I", commands, offset + 16)[0] != 0:
                raise ValueError("Encrypted executable")
        offset += size
    if platform != 2:
        raise ValueError("Expected an iOS device build, not a simulator build")
    if minimum_os > 15 << 16:
        raise ValueError("Executable does not support iOS 15.0")
    if signature is None:
        raise ValueError("Missing code signature and embedded entitlements")
    binary.seek(signature[0])
    blob = binary.read(signature[1])
    if len(blob) != signature[1] or len(blob) < 12:
        raise ValueError("Truncated code signature")
    magic, length, count = struct.unpack_from(">III", blob)
    if magic != 0xFADE0CC0 or length > len(blob) or 12 + count * 8 > length:
        raise ValueError("Invalid code signature superblob")
    entitlements = None
    has_der = is_adhoc = False
    slots = set()
    for index in range(count):
        slot, start = struct.unpack_from(">II", blob, 12 + index * 8)
        if slot in slots or start < 12 + count * 8 or start + 8 > length:
            raise ValueError("Invalid code signature slot")
        slots.add(slot)
        magic, size = struct.unpack_from(">II", blob, start)
        if size < 8 or start + size > length:
            raise ValueError("Truncated code signature slot")
        if slot == 0 and magic == 0xFADE0C02 and size >= 44:
            is_adhoc = bool(struct.unpack_from(">I", blob, start + 12)[0] & 2)
        elif slot == 5 and magic == 0xFADE7171:
            entitlements = plistlib.loads(blob[start + 8:start + size])
        elif slot == 7 and magic == 0xFADE7172:
            has_der = size > 8
    if not is_adhoc:
        raise ValueError("Expected an ad-hoc signature, not an Apple distribution identity")
    return entitlements, has_der


def verify(path, *, standalone=False):
    with zipfile.ZipFile(path) as archive:
        root = "Payload/Telegram.app/"
        info = plistlib.loads(archive.read(root + "Info.plist"))
        if info["CFBundleIdentifier"] != (DIRECT_ID if standalone else BUNDLE_ID):
            raise ValueError("Unexpected application identifier")
        if info.get("LocalClientStandalone", False) is not standalone:
            raise ValueError("Incorrect storage mode for this package")
        names = set(archive.namelist())
        if standalone and any(name.startswith(root + "PlugIns/") or ".appex/" in name for name in names):
            raise ValueError("Standalone package must not contain extensions")
        if any(name.endswith("embedded.mobileprovision") for name in names):
            raise ValueError("Distribution must not contain a placeholder provisioning profile")
        verified_bundles = []
        for name in sorted(names):
            if not name.endswith("/Info.plist"):
                continue
            bundle = PurePosixPath(name).parent
            if bundle.suffix not in (".app", ".appex", ".framework"):
                continue
            bundle_info = plistlib.loads(archive.read(name))
            if tuple(map(int, bundle_info["MinimumOSVersion"].split("."))) > (15, 0, 0):
                raise ValueError(f"Bundle does not support iOS 15.0: {bundle}")
            with archive.open(str(bundle / bundle_info["CFBundleExecutable"])) as binary:
                entitlements, has_der = inspect_macho(binary)
            if str(bundle / "_CodeSignature/CodeResources") not in names:
                raise ValueError(f"Missing resource seal: {bundle}")
            if bundle.suffix in (".app", ".appex"):
                if standalone:
                    if name != root + "Info.plist" or entitlements != {"get-task-allow": False}:
                        raise ValueError(f"Unexpected standalone app or entitlements: {bundle}")
                elif entitlements != bundle_entitlements(bundle_info["CFBundleIdentifier"]):
                    raise ValueError(f"Incorrect App Group, Keychain or identity entitlements: {bundle}")
                if not has_der:
                    raise ValueError(f"Missing iOS 15 DER entitlements: {bundle}")
            elif entitlements:
                raise ValueError(f"Framework must not carry application entitlements: {bundle}")
            verified_bundles.append(bundle_info["CFBundleIdentifier"])
        for name in names:
            if name.endswith(".dylib"):
                with archive.open(name) as binary:
                    entitlements, _ = inspect_macho(binary)
                if entitlements:
                    raise ValueError(f"Library must not carry application entitlements: {name}")

    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    metadata = {
        "bundle_id": info["CFBundleIdentifier"],
        "version": info["CFBundleShortVersionString"],
        "build": info["CFBundleVersion"],
        "architecture": "arm64",
        "platform": "iOS device",
        "minimum_os": info["MinimumOSVersion"],
        "signed": True,
        "signing": "ad-hoc",
        "installation": "Requires distribution re-signing" if standalone else "TrollStore",
        "apple_distribution_signed": False,
        "verified_bundles": verified_bundles,
        "sha256": digest.hexdigest(),
    }
    print(json.dumps(metadata, indent=2))
    return metadata


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("configure")
    packaging = commands.add_parser("package")
    packaging.add_argument("source", type=Path)
    packaging.add_argument("destination", type=Path)
    packaging.add_argument("--standalone", action="store_true")
    verification = commands.add_parser("verify")
    verification.add_argument("ipa", type=Path)
    verification.add_argument("--standalone", action="store_true")
    arguments = parser.parse_args()
    if arguments.command == "configure":
        configure()
    elif arguments.command == "package":
        package(arguments.source, arguments.destination, standalone=arguments.standalone)
    else:
        verify(arguments.ipa, standalone=arguments.standalone)
