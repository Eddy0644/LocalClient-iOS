#!/usr/bin/env python3
"""Run an already-built rules_apple test without a resident Bazel server."""

import argparse
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys


def run_command(command, *, cwd, env, log_path, timeout):
    with log_path.open("w") as log:
        process = subprocess.Popen(command, cwd=cwd, env=env, stdout=log,
                                   stderr=subprocess.STDOUT, start_new_session=True)
        try:
            status = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            try:
                os.killpg(process.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                pass
            # The launcher can exit before a descendant that ignores SIGTERM.
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
            log.write(f"\nNative test exceeded its {timeout}s deadline.\n")
            status = 124
    return status if status >= 0 else 128 - status


def collect(out, name, command):
    with (out / name).open("w") as log:
        try:
            result = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, timeout=15)
            print(name, "exit", result.returncode, flush=True)
        except (OSError, subprocess.TimeoutExpired) as error:
            print(name, str(error), flush=True)


def snapshot(out, phase):
    collect(out, f"{phase}-memory.log", ["vm_stat"])
    collect(out, f"{phase}-swap.log", ["sysctl", "hw.memsize", "vm.swapusage"])
    collect(out, f"{phase}-processes.log", ["ps", "-axo", "pid,ppid,%cpu,rss,comm"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target")
    parser.add_argument("udid")
    parser.add_argument("--timeout", required=True, type=int)
    parser.add_argument("--filter", default="")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--xcode-version", help="Execution toolchain; defaults to the repository build version")
    args = parser.parse_args()
    workspace = Path.cwd()
    relative = args.target.removeprefix("//").replace(":", "/")
    launcher = workspace / "bazel-bin" / relative
    runfiles = Path(str(launcher) + ".runfiles").resolve()
    if not launcher.is_file() or not (runfiles / "_main").is_dir():
        parser.error("Build the requested test target before running its generated launcher")
    out = (args.output or workspace / "bazel-testlogs" / relative).resolve()
    out.mkdir(parents=True, exist_ok=True)
    log_path = out / "test.log"
    if log_path.exists():
        parser.error(f"Refusing to overwrite previous test evidence: {out}")
    temporary = out / "tmp"
    temporary.mkdir()
    outputs = out / "test.outputs"
    outputs.mkdir()
    env = os.environ.copy()
    env.update({
        "RUNFILES_DIR": str(runfiles),
        "TEST_SRCDIR": str(runfiles),
        "TEST_WORKSPACE": "_main",
        "TEST_TARGET": args.target,
        "TEST_TMPDIR": str(temporary),
        "TEST_UNDECLARED_OUTPUTS_DIR": str(outputs),
        "TEST_PREMATURE_EXIT_FILE": str(out / "premature_exit"),
        "XML_OUTPUT_FILE": str(out / "test.xml"),
        "TESTBRIDGE_TEST_ONLY": args.filter,
        "XCODE_VERSION_OVERRIDE": args.xcode_version or json.loads((workspace / "versions.json").read_text())["xcode"],
    })
    snapshot(out, "before")
    status = run_command(
        [str(launcher), f"--destination=platform=ios_simulator,id={args.udid}"],
        cwd=runfiles / "_main", env=env, log_path=log_path, timeout=args.timeout,
    )
    with log_path.open() as log:
        shutil.copyfileobj(log, sys.stdout)
    snapshot(out, "after")
    if status == 0 and (out / "premature_exit").exists():
        print("Generated test runner did not complete its exit protocol", file=sys.stderr)
        status = 1
    if status != 0:
        collect(out, "device-screenshot.log", ["xcrun", "simctl", "io", args.udid,
                "screenshot", "--type=png", str(out / "device.png")])
        collect(out, "simulator.log", ["xcrun", "simctl", "spawn", args.udid, "log", "show",
                "--last", "10m", "--style", "compact", "--predicate",
                'process CONTAINS "Harness" OR process CONTAINS "TestHost" OR process == "testmanagerd" '
                'OR process == "InputUI" OR process CONTAINS[c] "keyboard" OR process CONTAINS[c] "TextInput" '
                'OR (process == "runningboardd" AND eventMessage CONTAINS "com.apple.InputUI")'])
        for line in (out / "after-processes.log").read_text().splitlines()[1:]:
            fields = line.split(None, 4)
            if len(fields) != 5:
                continue
            pid, _, _, _, executable = fields
            if executable.endswith(("/LocalSettingsHarness", "/ChatLifecycleHarness",
                                    "/DisplayAccessibilityTestHost", "/com.apple.CoreSimulator.CoreSimulatorService")):
                collect(out, f"process-{pid}.log", ["sample", pid, "1", "10",
                        "-file", str(out / f"process-{pid}.sample.txt")])
    return status


if __name__ == "__main__":
    sys.exit(main())
