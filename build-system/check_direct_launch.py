#!/usr/bin/env python3
"""Exercise the full standalone client in a fresh, disposable iPhone simulator."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

import ci


def main(udid, output, archive, recognize):
    def sim(command, *args, env=None):
        return subprocess.check_output(["xcrun", "simctl", command, udid, *args], env=env,
                                       timeout=90, text=True).strip()

    runtimes = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "runtimes", "-j"]))["runtimes"]
    devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "-j"]))["devices"]
    runtime, = [item for item in runtimes if any(device["udid"] == udid and device["name"] == "DirectLaunchCI"
                                                 for device in devices.get(item["identifier"], []))]
    print("Runtime:", runtime["version"], runtime["buildversion"])
    # WebKit 293831: some iOS 18 simulators omit their own overlay from the search path.
    swift = Path(runtime["bundlePath"]) / "Contents/Resources/RuntimeRoot/System/Cryptexes/OS/usr/lib/swift"
    env = os.environ.copy()
    if (swift / "libswiftWebKit.dylib").is_file():
        env["SIMCTL_CHILD_DYLD_FALLBACK_LIBRARY_PATH"] = str(swift)

    with tempfile.TemporaryDirectory() as staging:
        app = ci._stage_app(archive, Path(staging), standalone=True, simulator=True)
        sim("install", str(app))
    data = Path(sim("get_app_container", ci.BUNDLE_ID, "data"))
    base = data / "Library/Application Support/LocalClient"
    root = base / "telegram-data"
    if base.exists():
        raise RuntimeError("Expected a fresh simulator installation")

    def launch(phase, expected):
        print(phase, sim("launch", ci.BUNDLE_ID, env=env))
        screenshot = output / f"{phase}.png"
        deadline = time.monotonic() + 90
        while time.monotonic() < deadline:
            with screenshot.open("wb") as image:
                subprocess.run(["xcrun", "simctl", "io", udid, "screenshot", "--type=png", "-"],
                               stdout=image, check=True, timeout=30)
            result = subprocess.run([recognize, screenshot, expected], timeout=30)
            if result.returncode == 0:
                print(f"{phase}: visible {expected}")
                time.sleep(1)
                sim("terminate", ci.BUNDLE_ID)
                return
            if result.returncode != 1:
                result.check_returncode()
            time.sleep(1)
        raise RuntimeError(f"{phase}: did not see {expected}")

    sim("ui", "appearance", "light")
    launch("first", "startmessaging")
    key = (root / ".tempkey").read_bytes()
    state = root / "accounts-metadata/atomic-state"
    if len(key) != 48 or not state.stat().st_size:
        raise RuntimeError("Missing persisted database key or account metadata")
    sim("ui", "appearance", "dark")
    launch("relaunch", "startmessaging")
    if key != (root / ".tempkey").read_bytes() or not state.stat().st_size:
        raise RuntimeError("Private database was not preserved across launches")
    print("Account metadata present and private database key unchanged")

    # Only in this new CI simulator: make the parent a file so directory creation fails.
    # Keep the complete existing data directory intact; never upload it or its keys.
    saved = base.with_name("LocalClient.saved")
    base.rename(saved)
    base.touch(exist_ok=False)
    try:
        launch("storage-error", "cannotopenappdata")
    finally:
        base.unlink()
        saved.rename(base)


if __name__ == "__main__":
    main(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]), sys.argv[4])
