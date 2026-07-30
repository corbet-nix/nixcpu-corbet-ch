# lib/catalogue.nix
#
# The x86-64 microarchitecture-level catalogue: what each level actually REQUIRES of the silicon,
# as CPU feature flags, plus which real chips reach it -- the nixfs/lib/catalogue.nix precedent
# ("facts as data, not tuning advice") applied to instruction-set levels instead of filesystem
# tools. Nothing below is host inventory: every fact here is public vendor/psABI documentation --
# the same four-level scheme the x86-64 psABI supplement, Debian, Red Hat, and glibc's own ld.so
# hwcaps mechanism all agree on. `modules/nixcpu.nix`'s own `microarch` option restricts its values
# to exactly the keys of `microarchLevels` below, so this file is the one place a fifth level would
# ever be added.
#
# WHY A COMPILE-TIME LABEL MATTERS AT RUNTIME, NOT JUST DURING A BUILD. glibc has shipped
# hwcaps-aware shared-library resolution since 2.33: a distro ships one glibc/libm/etc. build per
# level under `/usr/lib/x86_64-linux-gnu/glibc-hwcaps/x86-64-vN/`, and the dynamic loader picks the
# fastest one the running CPU actually supports -- transparent to the binary, and forgiving: the
# loader falls back to the baseline build if the CPU doesn't qualify. `-march=x86-64-vN`
# (gcc >= 11, clang >= 12) is the compile-time half of the identical scheme, and it is NOT
# forgiving in the one case that matters most here: a KERNEL built with it. Userspace hitting an
# unsupported instruction takes a SIGILL, a caught, single-process death. A kernel doing the same
# in early boot code -- before any signal handler exists to catch anything -- takes the whole
# machine down instead. That asymmetry is the entire reason this catalogue exists: the fact a
# package name like `linux-cachyos-...-x86_64-v3` encodes needs to be checkable against the CPU
# it's about to run on, and nothing does that check today because nothing states the requirement
# outside that name.
#
# THIS CATALOGUE ONLY COVERS x86_64. There is no `aarch64-vN` entry: ARM's own feature-level scheme
# (the `armv8.0-a` .. `armv8.6-a` architecture profiles) is a different specification with
# different version semantics, and none of this operator's own hosts runs it yet to validate an
# entry against. See `modules/nixcpu.nix`'s own arch/microarch consistency assertion for why
# "aarch64 has no microarch value" is enforced outright rather than silently allowed to mean
# "not tracked yet".
{}:
{
  microarchLevels = {
    "x86_64-v1" = {
      requiredFeatures = [ "cmov" "cx8" "fpu" "fxsr" "mmx" "syscall" "sse" "sse2" ];
      gccMarch = "x86-64";
      representativeSilicon = ''
        The original AMD64/Intel 64 baseline (AMD K8, Intel Prescott -- 2003 onward). Every 64-bit
        x86 CPU sold since meets this level; it is not a real choice to opt into, only a floor.
      '';
    };

    "x86_64-v2" = {
      requiredFeatures = [ "cx16" "lahf_lm" "popcnt" "sse3" "sse4_1" "sse4_2" "ssse3" ];
      gccMarch = "x86-64-v2";
      representativeSilicon = ''
        Intel Nehalem (2008) onward, AMD Jaguar (2013) / Bulldozer (2011) onward.
      '';
    };

    "x86_64-v3" = {
      requiredFeatures = [ "avx" "avx2" "bmi1" "bmi2" "f16c" "fma" "lzcnt" "movbe" "osxsave" ];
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
      requiredFeatures = [ "avx512f" "avx512bw" "avx512cd" "avx512dq" "avx512vl" ];
      gccMarch = "x86-64-v4";
      representativeSilicon = ''
        Intel Skylake-X (2017) / Ice Lake (2019) onward, AMD Zen 4 (2022) onward -- the first AMD
        generation to add AVX-512.
      '';
    };
  };

  # Scheduler flavours this catalogue has actually met, informational only -- see
  # `modules/nixcpu.nix`'s own `scheduler` option for why this is deliberately NOT wired into a
  # closed `enum` the way `microarchLevels` above is: unlike the four-level x86-64 psABI scheme (one
  # fixed spec several vendors co-author), scheduler variants are an open, fast-moving set of
  # out-of-tree patches, and this repo has no business gate-keeping tomorrow's.
  schedulerFlavours = {
    eevdf = {
      summary = "Earliest Eligible Virtual Deadline First -- CFS's replacement, mainline default since Linux 6.6.";
      knownFeatures = [ "PLACE_LAG" "RUN_TO_PARITY" "PREFER_LATENCY" ];
    };

    bore = {
      summary = ''
        Burst-Oriented Response Enhancer -- a community patch (shipped by CachyOS and others)
        layered ON TOP of EEVDF: re-biases each task's vruntime by an observed burst score, for
        desktop/interactive responsiveness. Not upstream, and not a distinct scheduler class -- a
        BORE kernel still exposes EEVDF's own sched_features flags underneath the re-biased
        accounting, which is exactly why `knownFeatures` below is identical to eevdf's.
      '';
      knownFeatures = [ "PLACE_LAG" "RUN_TO_PARITY" "PREFER_LATENCY" ];
    };
  };
}
