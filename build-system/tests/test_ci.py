import contextlib
import importlib.util
import io
from pathlib import Path
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile


spec = importlib.util.spec_from_file_location("ci", Path(__file__).resolve().parents[1] / "ci.py")
ci = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ci)


def macho(entitlements, *, signed=True, der=True, platform=2, minimum_os=15 << 16):
    # Structural fixtures only. Real code/resource hashes are checked by macOS codesign
    # against the complete release app in ci.package, not by this Mach-O parser.
    commands = struct.pack("<6I", 0x32, 24, platform, minimum_os, 27 << 16, 0)
    signature = b""
    if signed:
        directory = struct.pack(">9I4BI", 0xFADE0C02, 44, 0x20400, 2, 44, 44, 0, 0, 0, 32, 2, 0, 12, 0)
        slots = [(0, directory)]
        if entitlements is not None:
            xml = plistlib.dumps(entitlements)
            slots.append((5, struct.pack(">II", 0xFADE7171, len(xml) + 8) + xml))
            if der:
                slots.append((7, struct.pack(">II", 0xFADE7172, 10) + b"\x31\x00"))
        offset = 12 + len(slots) * 8
        indices = b""
        payload = b""
        for slot, data in slots:
            indices += struct.pack(">II", slot, offset)
            payload += data
            offset += len(data)
        signature = struct.pack(">III", 0xFADE0CC0, offset, len(slots)) + indices + payload
        commands += struct.pack("<4I", 0x1D, 16, 32 + len(commands) + 16, len(signature))
    return struct.pack("<8I", 0xFEEDFACF, 0x0100000C, 0, 2, 2 if signed else 1, len(commands), 0, 0) + commands + signature


class PackagePolicyTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.path = Path(self.temporary.name) / "tg3LocalClient.ipa"

    def archive(self, *, main_options=None, extension_entitlements=None, extension_options=None):
        with zipfile.ZipFile(self.path, "w") as archive:
            for root, bundle_id, options, entitlements in [
                ("Payload/Telegram.app", ci.BUNDLE_ID, main_options or {}, ci.bundle_entitlements(ci.BUNDLE_ID)),
                ("Payload/Telegram.app/PlugIns/Share.appex", ci.BUNDLE_ID + ".Share", extension_options or {}, extension_entitlements),
            ]:
                if entitlements is None:
                    entitlements = ci.bundle_entitlements(bundle_id)
                archive.writestr(root + "/Info.plist", plistlib.dumps({
                    "CFBundleIdentifier": bundle_id, "CFBundleExecutable": "Client",
                    "CFBundleShortVersionString": "13.2", "CFBundleVersion": "3", "MinimumOSVersion": "15.0",
                }))
                archive.writestr(root + "/Client", macho(entitlements, **options))
                archive.writestr(root + "/_CodeSignature/CodeResources", plistlib.dumps({}))

    def verify(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return ci.verify(self.path)

    def test_verification_preserves_downloaded_provenance(self):
        self.archive()
        metadata = self.path.with_suffix(".build.json")
        checksum = self.path.with_suffix(".ipa.sha256")
        metadata.write_text('{"commit":"original-ci-commit","run":"original-run"}')
        checksum.write_text("downloaded checksum")
        result = self.verify()
        self.assertIn(ci.BUNDLE_ID + ".Share", result["verified_bundles"])
        self.assertEqual(metadata.read_text(), '{"commit":"original-ci-commit","run":"original-run"}')
        self.assertEqual(checksum.read_text(), "downloaded checksum")

    def test_rejects_previous_unsigned_delivery(self):
        self.archive(main_options={"signed": False})
        with self.assertRaisesRegex(ValueError, "Missing code signature"):
            self.verify()

    def test_rejects_missing_extension_app_group(self):
        entitlements = ci.bundle_entitlements(ci.BUNDLE_ID + ".Share")
        del entitlements["com.apple.security.application-groups"]
        self.archive(extension_entitlements=entitlements)
        with self.assertRaisesRegex(ValueError, "Incorrect App Group"):
            self.verify()

    def test_rejects_incorrect_keychain_identity(self):
        entitlements = ci.bundle_entitlements(ci.BUNDLE_ID + ".Share")
        entitlements["keychain-access-groups"] = ["TROLLTROLL.*"]
        self.archive(extension_entitlements=entitlements)
        with self.assertRaisesRegex(ValueError, "Keychain"):
            self.verify()

    def test_rejects_private_debugging_entitlements(self):
        entitlements = ci.bundle_entitlements(ci.BUNDLE_ID + ".Share")
        entitlements["com.apple.private.cs.debugger"] = True
        self.archive(extension_entitlements=entitlements)
        with self.assertRaisesRegex(ValueError, "entitlements"):
            self.verify()

    def test_rejects_missing_der_on_ios15(self):
        self.archive(extension_options={"der": False})
        with self.assertRaisesRegex(ValueError, "DER entitlements"):
            self.verify()

    def test_rejects_simulator_or_newer_os_extension(self):
        for options, error in [({"platform": 7}, "not a simulator"), ({"minimum_os": 16 << 16}, "iOS 15.0")]:
            with self.subTest(options=options):
                self.archive(extension_options=options)
                with self.assertRaisesRegex(ValueError, error):
                    self.verify()

    def test_rejects_placeholder_profiles_in_extensions(self):
        self.archive()
        with zipfile.ZipFile(self.path, "a") as archive:
            archive.writestr("Payload/Telegram.app/PlugIns/Share.appex/embedded.mobileprovision", b"placeholder")
        with self.assertRaisesRegex(ValueError, "provisioning profile"):
            self.verify()

    def test_rejects_zip_paths_outside_the_app_before_extraction(self):
        with zipfile.ZipFile(self.path, "w") as archive:
            archive.writestr("../outside", b"unexpected")
        with zipfile.ZipFile(self.path) as archive:
            with self.assertRaisesRegex(ValueError, "Unexpected archive member"):
                ci.extract_app(archive, Path(self.temporary.name))

    def test_standalone_is_separate_from_the_grouped_app_and_has_no_plugins(self):
        self.archive()
        staging = Path(self.temporary.name) / "staging"
        with zipfile.ZipFile(self.path) as archive:
            ci.extract_app(archive, staging)
        app = staging / "Payload/Telegram.app"
        info = plistlib.loads((app / "Info.plist").read_bytes())
        info["BGTaskSchedulerPermittedIdentifiers"] = [ci.BUNDLE_ID + ".cleanup"]
        info["CFBundleURLTypes"] = [{"CFBundleURLName": ci.BUNDLE_ID, "CFBundleURLSchemes": ["tg"]}]
        (app / "Info.plist").write_bytes(plistlib.dumps(info))
        ci._prepare_standalone(app)
        direct = plistlib.loads((app / "Info.plist").read_bytes())
        self.assertNotEqual(direct["CFBundleIdentifier"], ci.BUNDLE_ID)
        self.assertIs(direct["LocalClientStandalone"], True)
        self.assertEqual(direct["BGTaskSchedulerPermittedIdentifiers"], [ci.DIRECT_ID + ".cleanup"])
        self.assertEqual(direct["CFBundleURLTypes"], [{"CFBundleURLName": ci.DIRECT_ID, "CFBundleURLSchemes": ["tg"]}])
        self.assertFalse((app / "PlugIns").exists())
        self.assertIn(ci.BUNDLE_ID + ".Share", self.verify()["verified_bundles"])

    def test_simulator_preserves_the_linked_identifier_without_plugins(self):
        self.archive()
        staging = Path(self.temporary.name) / "simulator"
        with zipfile.ZipFile(self.path) as archive:
            ci.extract_app(archive, staging)
        app = staging / "Payload/Telegram.app"
        ci._prepare_standalone(app, simulator=True)
        info = plistlib.loads((app / "Info.plist").read_bytes())
        self.assertEqual(info["CFBundleIdentifier"], ci.BUNDLE_ID)
        self.assertIs(info["LocalClientStandalone"], True)
        self.assertFalse((app / "PlugIns").exists())

    def test_standalone_rejects_wrong_storage_mode_group_claims_and_extensions(self):
        for marker, claims, plugin, error in [
            (False, {"get-task-allow": False}, False, "storage mode"),
            (True, ci.bundle_entitlements(ci.BUNDLE_ID), False, "entitlements"),
            (True, {"get-task-allow": True}, False, "entitlements"),
            (True, {"get-task-allow": False}, True, "extensions"),
        ]:
            with self.subTest(error=error), zipfile.ZipFile(self.path, "w") as archive:
                root = "Payload/Telegram.app/"
                archive.writestr(root + "Info.plist", plistlib.dumps({
                    "CFBundleIdentifier": ci.DIRECT_ID, "CFBundleExecutable": "Client",
                    "MinimumOSVersion": "15.0", "LocalClientStandalone": marker,
                }))
                archive.writestr(root + "Client", macho(claims))
                archive.writestr(root + "_CodeSignature/CodeResources", plistlib.dumps({}))
                if plugin:
                    archive.writestr(root + "PlugIns/Share.appex/Client", b"unexpected")
            with self.assertRaisesRegex(ValueError, error):
                ci.verify(self.path, standalone=True)

    @unittest.skipUnless(sys.platform == "darwin", "Requires the real Apple device linker and codesign")
    def test_native_packager_embeds_entitlements_in_app_and_extension(self):
        staging = Path(self.temporary.name) / "input"
        app = staging / "Payload/Telegram.app"
        extension = app / "PlugIns/Share.appex"
        extension.mkdir(parents=True)
        executable = app / "Client"
        subprocess.run([
            "xcrun", "--sdk", "iphoneos", "clang", "-arch", "arm64",
            "-miphoneos-version-min=15.0", "-Wl,-no_adhoc_codesign",
            "-x", "c", "-", "-o", str(executable),
        ], input=b"int main(void) { return 0; }\n", check=True)
        shutil.copy2(executable, extension / "Client")
        for bundle, suffix, kind in [(app, "", "APPL"), (extension, ".Share", "XPC!")]:
            (bundle / "Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": ci.BUNDLE_ID + suffix, "CFBundleExecutable": "Client",
                "CFBundlePackageType": kind, "CFBundleShortVersionString": "13.2",
                "CFBundleVersion": "3", "MinimumOSVersion": "15.0",
            }))
            (bundle / "embedded.mobileprovision").write_bytes(b"build-only placeholder")
        source = staging / "input.ipa"
        with zipfile.ZipFile(source, "w") as archive:
            for path in app.rglob("*"):
                archive.write(path, path.relative_to(staging))
        with contextlib.redirect_stdout(io.StringIO()):
            ci.package(source, self.path)
        result = self.verify()
        self.assertEqual(set(result["verified_bundles"]), {ci.BUNDLE_ID, ci.BUNDLE_ID + ".Share"})
        self.assertEqual(result["signing"], "ad-hoc")
        self.assertEqual(self.path.with_suffix(".ipa.sha256").read_text(), f"{result['sha256']}  {self.path.name}\n")
        direct = self.path.with_name("Direct.ipa")
        with contextlib.redirect_stdout(io.StringIO()):
            ci.package(source, direct, standalone=True)
            standalone = ci.verify(direct, standalone=True)
        self.assertEqual(standalone["verified_bundles"], [ci.DIRECT_ID])
        self.assertFalse(standalone["apple_distribution_signed"])
        with self.assertRaisesRegex(ValueError, "application identifier"):
            ci.verify(direct)
        self.assertEqual(self.verify(), result)


if __name__ == "__main__":
    unittest.main()
