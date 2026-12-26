# A machine whose clock runs several times faster than the real one, so that a test lives through
# WireGuard's minutes in seconds. The kernel and the programs are those of a host: Linux is only told
# that its processor counts slower than it does, and takes its count for the time.
{ lib, pkgs }:
let
  countPerSecond = pkgs.runCommandCC "count-per-second" { } ''
    mkdir -p $out/bin
    $CC -O2 -Wall -Werror -o $out/bin/count-per-second ${pkgs.writeText "count-per-second.c" ''
      #include <stdio.h>
      #include <time.h>
      #include <x86intrin.h>

      static double now(void) {
        struct timespec at;
        clock_gettime(CLOCK_MONOTONIC_RAW, &at);
        return at.tv_sec + at.tv_nsec / 1e9;
      }

      int main(void) {
        double from = now();
        unsigned long long first = __rdtsc();
        while (now() - from < 0.5)
          ;
        unsigned long long last = __rdtsc();
        printf("%.0f\n", (last - first) / (now() - from) / 1000);
      }
    ''}
  '';
in
# What a test script begins with, before its machines start. A clock that is `1` times as fast is the real one.
times:
lib.optionalString (times != 1) ''
  import os
  import subprocess

  # The driver of the clock chip would set each machine back to the real time while it starts, each at
  # another moment, and island takes no offer to pair that is half a minute old.
  counted = int(subprocess.check_output(["${countPerSecond}/bin/count-per-second"]))
  os.environ["QEMU_KERNEL_PARAMS"] = f"no-kvmclock clocksource=tsc tsc=reliable tsc_early_khz={counted // ${toString times}} module_blacklist=rtc_cmos"
''
