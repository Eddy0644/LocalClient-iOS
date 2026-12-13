#!/usr/bin/env bash
set -euo pipefail
mkdir -p "$RUNNER_TEMP/chat-lifecycle-proof/runtime"
xcrun simctl runtime list -j > "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-images-initial.json"
[ ! -e /private/var/run/com.apple.security.cryptexd/mnt/iOS_23F77 ]
RUNTIME_DOWNLOAD="$RUNNER_TEMP/tg6-runtime-download"
mkdir -p "$RUNTIME_DOWNLOAD"
python3 - "$RUNNER_TEMP/chat-lifecycle-proof/runtime" "$RUNTIME_DOWNLOAD" <<'PY'
import base64
import hashlib
import json
import ssl
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
proof, download = map(Path, sys.argv[1:])
initial = json.loads((proof / "runtime-images-initial.json").read_text())
assert not any(image.get("build") == "23F77" for image in initial.values()), initial
root = urllib.request.urlopen("https://www.apple.com/appleca/AppleIncRootCertificate.cer", timeout=30).read()
assert hashlib.sha256(root).hexdigest() == "b0b1730ecbc7ff4505142c49f1295e6eda6bcaed7e2c68c5be91b5a11001f024"
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
tls.load_verify_locations(cadata=ssl.DER_cert_to_PEM_cert(root))
request = {
    "ClientVersion": 2,
    "AssetAudience": "02d8e57e-dd1c-4090-aa50-b4ed2aef0062",
    "AssetType": "com.apple.MobileAsset.iOSSimulatorRuntime",
    "RequestedBuild": "23F77",
}
try:
    response = urllib.request.urlopen(urllib.request.Request(
        "https://gdmf.apple.com/v2/assets", data=json.dumps(request).encode(),
        headers={"Content-Type": "application/json"},
    ), context=tls, timeout=30).read().decode()
except urllib.error.HTTPError as error:
    print("Apple asset request failed:", error.code, error.read().decode(), flush=True)
    raise
metadata = json.loads(base64.urlsafe_b64decode(response.split(".")[1] + "==="))
assets = [asset for asset in metadata["Assets"] if asset.get("Build") == "23F77" and asset.get("Architectures") == ["arm64"]]
assert len(assets) == 1, assets
asset = assets[0]
assert asset.get("SimulatorVersion") == "26.5" and asset.get("_CompressionAlgorithm") == "AppleArchive", asset
(proof / "runtime-asset.json").write_text(json.dumps(asset, indent=2))
url = urllib.parse.urljoin(asset["__BaseURL"], asset["__RelativePath"])
parsed = urllib.parse.urlsplit(url)
assert parsed.scheme == "https" and parsed.hostname == "updates.cdn-apple.com", url
archive = download / "runtime.aar"
digest = hashlib.sha256()
total = 0
print("Downloading exact arm64 runtime asset:", url, flush=True)
with urllib.request.urlopen(url, timeout=60) as source, archive.open("xb") as output:
    while chunk := source.read(1024 * 1024):
        output.write(chunk)
        digest.update(chunk)
        total += len(chunk)
assert total == asset["_DownloadSize"], (total, asset["_DownloadSize"])
assert digest.digest() == base64.b64decode(asset["_Measurement-SHA256"]), digest.hexdigest()
(proof / "runtime-download.sha256").write_text(f"{digest.hexdigest()}  {archive.name}\n")
print("Verified runtime asset:", total, digest.hexdigest(), flush=True)
extracted = download / "extracted"
extracted.mkdir()
source = download / "empty-source"
source.mkdir()
# MobileAsset archives wrap their payload in metadata operations, not ordinary file entries.
with (proof / "runtime-extraction.log").open("w") as log:
    subprocess.run(["aa", "patch", "-i", str(archive), "-src", str(source), "-dst", str(extracted), "-key-value", "base64:" + asset["ArchiveDecryptionKey"], "-v"], stdout=log, stderr=subprocess.STDOUT, check=True)
(proof / "runtime-extracted-files.json").write_text(json.dumps([
    {"path": str(path.relative_to(extracted)), "size": path.stat().st_size}
    for path in sorted(extracted.rglob("*")) if path.is_file()
], indent=2))
images = list(extracted.rglob("*.dmg"))
assert len(images) == 1, images
(proof / "runtime-image-path.txt").write_text(str(images[0]) + "\n")
PY
IFS= read -r RUNTIME_IMAGE < "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-image-path.txt"
xcrun simctl runtime add "$RUNTIME_IMAGE" \
  2>&1 | tee "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-registration.log"
xcrun simctl runtime dyld_shared_cache update com.apple.CoreSimulator.SimRuntime.iOS-26-5 \
  2>&1 | tee "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-cache.log"
xcrun simctl runtime list -j > "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-images-before.json"
xcrun simctl list runtimes -j > "$RUNNER_TEMP/chat-lifecycle-proof/runtime/installed-runtimes.json"
python3 - "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-images-before.json" "$RUNNER_TEMP/chat-lifecycle-proof/runtime/installed-runtimes.json" <<'PY'
import json
import sys
from pathlib import Path
images = json.loads(Path(sys.argv[1]).read_text())
assert not any(image.get("build") == "23F77" and image.get("kind") != "Disk Image" for image in images.values()), images
target = [image for image in images.values() if image.get("build") == "23F77" and image.get("state") == "Ready"]
assert len(target) == 1, target
assert target[0].get("kind") == "Disk Image", target
runtimes = json.loads(Path(sys.argv[2]).read_text())["runtimes"]
selected = [runtime for runtime in runtimes if runtime.get("identifier") == "com.apple.CoreSimulator.SimRuntime.iOS-26-5"]
assert len(selected) == 1, selected
assert selected[0].get("isAvailable") and selected[0].get("buildversion") == "23F77", selected
assert selected[0].get("bundlePath") == target[0]["runtimeBundlePath"], (selected, target)
print("Pinned iOS 26.5 runtime resolves to the sole ready plain disk image:", selected[0])
PY
xcrun simctl runtime list > "$RUNNER_TEMP/chat-lifecycle-proof/runtime/runtime-images-before.log"
