#!/usr/bin/env python3
"""Bound cold-boot host settling before an unchanged simulator UI test."""

import argparse
import ctypes
import time


def _host_cpu_ticks():
    system = ctypes.CDLL("/usr/lib/libSystem.B.dylib")
    system.mach_host_self.restype = ctypes.c_uint32
    system.host_statistics.argtypes = [
        ctypes.c_uint32, ctypes.c_int, ctypes.POINTER(ctypes.c_int32),
        ctypes.POINTER(ctypes.c_uint32),
    ]
    system.host_statistics.restype = ctypes.c_int
    host = system.mach_host_self()

    def read():
        ticks = (ctypes.c_int32 * 4)()
        count = ctypes.c_uint32(4)
        # HOST_CPU_LOAD_INFO: cumulative user, system, idle and nice ticks across all CPUs.
        status = system.host_statistics(host, 3, ticks, ctypes.byref(count))
        if status != 0 or count.value != 4:
            raise RuntimeError(f"host_statistics failed: status={status}, count={count.value}")
        return tuple(tick & 0xffffffff for tick in ticks)

    return read


def wait_for_idle(timeout, log):
    deadline = time.monotonic() + timeout
    read_ticks = _host_cpu_ticks()
    previous = read_ticks()
    consecutive = 0
    while (remaining := deadline - time.monotonic()) > 0:
        time.sleep(min(2, remaining))
        current = read_ticks()
        delta = [(end - start) & 0xffffffff for start, end in zip(previous, current)]
        total = sum(delta)
        if total == 0:
            raise ValueError("Host CPU counters did not advance")
        idle = 100 * delta[2] / total
        log.write(f"sample_epoch={time.time():.6f}\ncpu_ticks_start={previous}\n"
                  f"cpu_ticks_end={current}\nCPU usage: {idle:.2f}% idle\n\n")
        log.flush()
        previous = current
        if time.monotonic() >= deadline:
            break
        consecutive = consecutive + 1 if idle >= 50 else 0
        print(f"Host idle={idle:.2f}%; settled samples={consecutive}/3", flush=True)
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
