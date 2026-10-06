# SPDX-License-Identifier: MIT OR Apache-2.0
# The x86-64 microarchitecture-level catalogue: what each level REQUIRES of the silicon as CPU
# feature flags, plus which real chips reach it -- public vendor/psABI documentation (the same
# four-level scheme the x86-64 psABI supplement, Debian, Red Hat, and glibc's ld.so hwcaps
# mechanism all agree on), not host inventory. `modules/nixcpu.nix`'s `microarch` option restricts
# its values to exactly these keys, so this file is the one place a fifth level gets added.
#
# WHY THIS MATTERS AT RUNTIME: userspace built with `-march=x86-64-vN` and run on a CPU that
# doesn't qualify takes a SIGILL -- a caught, single-process death. A KERNEL built the same way and
# run on unsupported silicon faults in early boot code, before any handler exists to catch it,
# taking down the whole machine instead. That asymmetry is why a fact like `linux-cachyos-...-
# x86_64-v3` needs to be checkable against the CPU it's about to run on, which is what this
# catalogue exists to make possible.
#
# x86_64 only: no `aarch64-vN` entry. ARM's own `armv8.0-a`..`armv8.6-a` profiles are a different
# spec with different version semantics, and no host here runs one to validate an entry against.
{ }:
{
  microarchLevels = {
    "x86_64-v1" = {
      requiredFeatures = [
        "cmov"
        "cx8"
        "fpu"
        "fxsr"
        "mmx"
        "syscall"
        "sse"
        "sse2"
      ];
      gccMarch = "x86-64";
      representativeSilicon = ''
        The original AMD64/Intel 64 baseline (AMD K8, Intel Prescott -- 2003 onward). Every 64-bit
        x86 CPU sold since meets this level; it is not a real choice to opt into, only a floor.
      '';
    };

    "x86_64-v2" = {
      requiredFeatures = [
        "cx16"
        "lahf_lm"
        "popcnt"
        "sse3"
        "sse4_1"
        "sse4_2"
        "ssse3"
      ];
      gccMarch = "x86-64-v2";
      representativeSilicon = ''
        Intel Nehalem (2008) onward, AMD Jaguar (2013) / Bulldozer (2011) onward.
      '';
    };

    "x86_64-v3" = {
      requiredFeatures = [
        "avx"
        "avx2"
        "bmi1"
        "bmi2"
        "f16c"
        "fma"
        "lzcnt"
        "movbe"
        "osxsave"
      ];
      gccMarch = "x86-64-v3";
      representativeSilicon = ''
        Intel Haswell (2013) onward, AMD Excavator (2015) / Zen (2017) onward. Every AMD Zen
        generation through Zen 3 tops out here: none of them implement AVX-512, so a Zen 1/2/3 host
        is v3 at best, never v4, no matter its core count or clock speed -- this is exactly why a
        Zen 3 host's own performance-oriented kernel build (CachyOS's default flavour among others)
        targets `-march=x86-64-v3`, not v4.
      '';
    };

    "x86_64-v4" = {
      requiredFeatures = [
        "avx512f"
        "avx512bw"
        "avx512cd"
        "avx512dq"
        "avx512vl"
      ];
      gccMarch = "x86-64-v4";
      representativeSilicon = ''
        Intel Skylake-X (2017) / Ice Lake (2019) onward, AMD Zen 4 (2022) onward -- the first AMD
        generation to add AVX-512.
      '';
    };
  };

  # Scheduler flavours this catalogue has met, informational only -- deliberately not a closed
  # `enum` like `microarchLevels` above: it's an open, fast-moving set of out-of-tree patches.
  schedulerFlavours = {
    eevdf = {
      summary = "Earliest Eligible Virtual Deadline First -- CFS's replacement, mainline default since Linux 6.6.";
      knownFeatures = [
        "PLACE_LAG"
        "RUN_TO_PARITY"
        "PREFER_LATENCY"
      ];
    };

    bore = {
      summary = ''
        Burst-Oriented Response Enhancer -- a community patch (shipped by CachyOS and others)
        layered ON TOP of EEVDF: re-biases each task's vruntime by an observed burst score, for
        desktop/interactive responsiveness. Not upstream, and not a distinct scheduler class -- a
        BORE kernel still exposes EEVDF's own sched_features flags underneath the re-biased
        accounting, which is exactly why `knownFeatures` below is identical to eevdf's.
      '';
      knownFeatures = [
        "PLACE_LAG"
        "RUN_TO_PARITY"
        "PREFER_LATENCY"
      ];
    };
  };
}
