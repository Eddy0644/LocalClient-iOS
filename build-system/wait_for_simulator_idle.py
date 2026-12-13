#!/usr/bin/env python3
"""Bound cold-boot host settling before an unchanged simulator UI test."""

import argparse
import re
import subprocess
import time


def wait_for_idle(timeout, log):
    deadline = time.monotonic() + timeout
    consecutive = 0
    while (remaining := deadline - time.monotonic()) > 0:
        # The first top sample is a lifetime average; only the second is an interval sample.
        sample = subprocess.run(
            ["top", "-l", "2", "-s", "2", "-n", "0"],
            capture_output=True, text=True, check=True, timeout=min(15, remaining),
        ).stdout
        log.write(f"sample_epoch={time.time():.6f}\n{sample}\n")
        log.flush()
        idle = re.findall(r"CPU usage:.*?([0-9]+(?:\.[0-9]+)?)% idle", sample)
        if len(idle) != 2 or not 0 <= float(idle[-1]) <= 100:
            raise ValueError("top did not return two valid CPU interval samples")
        consecutive = consecutive + 1 if float(idle[-1]) >= 50 else 0
        print(f"Host idle={idle[-1]}%; settled samples={consecutive}/3", flush=True)
        if consecutive == 3:
            return
    raise TimeoutError("Host did not retain 50% idle CPU for three samples within the setup deadline")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log")
    args = parser.parse_args()
    with open(args.log, "x") as log:
        wait_for_idle(180, log)


if __name__ == "__main__":
    main()
