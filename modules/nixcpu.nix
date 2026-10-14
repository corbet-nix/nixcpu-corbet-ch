# SPDX-License-Identifier: MIT OR Apache-2.0
# The CPU domain as declared facts: instruction-set family, the microarch level a host's kernel/
# toolchain is built to require, physical-core/logical-thread topology (incl. P/E asymmetry), and
# scheduler flavour. nixhost's Level-1 `resources.cpu` fact, split into its own repo the way
# `nixstorage.disks` and `nixiam.posix` each own one Level-1 resource.
#
# PURE DATA: no `pkgs`, no `systemd.services`, no packages. Nothing here reads `/proc/cpuinfo`,
# verifies a declared fact against real silicon, builds/selects a kernel, or tunes a scheduler --
# every option is a stated fact, exactly like `nixiam.posix`'s `identities.<name>.uid` is stated
# rather than probed. That boundary is deliberate: it's what lets this module be imported by any
# host regardless of size or OS (see the three-backend export in flake.nix) at zero cost. The
# moment it grows a unit "just this once" that stops being true, permanently -- automation that
# verifies or acts on this data (checking `microarch` against booted silicon, applying `scheduler`
# via cmdline/sysctl) belongs in a module that already owns kernels/sysctls, and consumes this one,
# never the reverse.
#
# Assertions below check the STATED facts for INTERNAL consistency only (does the microarch level
# make sense for the instruction-set family; do the numbers add up) -- never against ground truth
# this module has no way to observe.
{ config, lib, ... }:

with lib;

let
  cfg = config.nixcpu;

  catalogue = import ../lib/catalogue.nix { };
  microarchNames = attrNames catalogue.microarchLevels;

  coreGroupSubmodule =
    groupLabel:
    types.submodule {
      options = {
        cores = mkOption {
          type = types.ints.positive;
          description = "Physical cores in this host's ${groupLabel} group.";
        };
        threadsPerCore = mkOption {
          type = types.ints.positive;
          example = 1;
          description = ''
            Logical threads PER CORE in this host's ${groupLabel} group -- 2 for a conventional
            SMT/hyperthreaded core, 1 for a core with no SMT at all. Intel's own Lunar Lake generation
            drops hyperthreading on BOTH its P-cores and E-cores, so a hybrid host built on it has
            `threadsPerCore = 1` in every group -- the asymmetry there is in `cores` and clock/IPC
            characteristics the silicon vendor documents, never in per-core thread count. Getting this
            field wrong under-or-overstates exactly the number `nixcpu.threads` is supposed to total
            against, silently, in the one field a consumer would otherwise trust without question.
          '';
        };
      };
    };
in
{
  options.nixcpu = {
    enable = mkEnableOption ''
      declaring this host's own CPU facts -- instruction-set family, microarchitecture level,
      core/thread topology (including P/E asymmetry), and scheduler flavour -- for something else
      (nixhost's own resources.cpu projection, a cross-host audit) to read back
    '';

    arch = mkOption {
      type = types.enum [
        "x86_64"
        "aarch64"
      ];
      example = "x86_64";
      description = ''
        Which instruction-set family this host's CPU actually is. No default: an aarch64 machine
        (a Mac managed by nix-darwin, an ARM VPS) is a real, near-term member of any deployment that
        already runs x86_64 elsewhere, and a module that silently assumed x86_64 here would make
        every downstream fact this repo declares -- `microarch` above all, see its own description
        -- wrong by construction for that host, with no loud error pointing at why. Required
        whenever `enable` is true, exactly like `nixiam.posix.identities.<name>.uid` has no
        default: this is precisely the kind of per-host fact a declaration exists to force someone
        to state, never to guess.
      '';
    };

    vendor = mkOption {
      type = types.nullOr (
        types.enum [
          "amd"
          "intel"
        ]
      );
      default = null;
      example = "amd";
      description = ''
        CPU vendor when this host exposes a physical x86 CPU that one of nixcpu's vendor-specific
        consumers must select for. `null` (the default) means either that no such selection is
        needed or that this module deliberately does not claim a vendor: ARM, a virtual CPU whose
        provider is free to change backing hardware, and a container that merely shares an outer
        host's kernel are all valid examples.

        This is a fact, never a runtime probe. A package backend may use it only when an explicitly
        enabled capability needs vendor-specific software; it never installs an Intel or AMD stack
        merely because this field is present.
      '';
    };

    execution = mkOption {
      type = types.nullOr (
        types.enum [
          "bare-metal"
          "virtual-machine"
          "container"
        ]
      );
      default = null;
      example = "bare-metal";
      description = ''
        How this operating system reaches its CPU. `bare-metal` means it owns the boot path and may
        explicitly opt into host microcode or physical-CPU diagnostics. `virtual-machine` means the
        cloud or hypervisor owns microcode and physical power policy even if CPUID currently reports
        an Intel or AMD vendor. `container` means the outer host owns the kernel and all CPU control
        surfaces. `null` (the default) makes no execution claim and cannot enable any package
        capability that would act on physical CPU state.

        This intentionally does not model a cloud guest's capacity contract. vCPUs, sustained CPU
        fractions, credits, and minimum-platform guarantees belong to nixvps: they are provider
        allocation facts, not physical-core topology.
      '';
    };

    msrAvailable = mkOption {
      type = types.bool;
      default = false;
      example = true;
      description = ''
        Whether this operating system has a usable `/dev/cpu/*/msr` interface for its own CPU.
        Defaults to `false`, the safe answer for guests and containers. A host may opt into the
        `msr` diagnostic capability only after declaring this fact true; the capability never loads
        a kernel module or writes an MSR by itself.
      '';
    };

    microarch = mkOption {
      type = types.nullOr (types.enum microarchNames);
      default = null;
      example = "x86_64-v3";
      description = ''
        Which x86-64 psABI microarchitecture level (see `lib.catalogue.microarchLevels` for exactly
        what each one requires and which real chips reach it) this host's OWN kernel and toolchain
        are actually BUILT to require -- not merely what the silicon happens to be capable of,
        though in a correct declaration the two agree. `null` (the default): not declared.

        THE CONCRETE FAILURE THIS CLOSES. A kernel built with `-march=x86-64-v3` (a real, shipping
        performance-kernel default today) does not run slower or degrade gracefully on a CPU that
        lacks full AVX2+BMI2+FMA -- it does not boot at all: an illegal-instruction fault inside
        early boot code that runs before any handler exists to catch it, taking down the whole
        machine rather than one process. Today that requirement exists NOWHERE as a declared fact
        -- only buried inside a package name (`linux-cachyos-...-x86_64-v3`) that nothing
        cross-checks against the CPU it is about to run on. Declaring it here is what makes that
        cross-check possible at all. This module itself only checks the one thing it CAN check
        without reading real hardware: that the level named is even coherent for `arch` (see the
        arch/microarch assertion below) -- verifying it against the actual silicon's real feature
        flags is a job for whatever DOES read `/proc/cpuinfo`, once this fact exists for it to check
        against.

        Restricted to exactly `lib.catalogue.microarchLevels`' own keys -- there is no `aarch64-vN`
        value to even choose by typo, because the catalogue defines none (see that file's own
        header for why).
      '';
    };

    features = mkOption {
      type = types.nullOr (types.listOf types.str);
      default = null;
      example = [
        "avx2"
        "avx512f"
        "fma"
      ];
      description = ''
        The CPU flags this host's processors ALL have, as /proc/cpuinfo names them (`pni` is SSE3,
        `abm` is LZCNT) -- recorded from the machine, for example by nixos-facter, whose
        `hardware.cpu[].features` is exactly this list. `null` (the default): not recorded.

        A recorded fact, never a probe: this module still reads nothing from the host it is
        evaluated on. It carries what `microarch` cannot state. The four psABI levels end at
        `x86_64-v4`, but a kernel tuned for one CPU family (`-march=znver4`) also needs AVX-512
        VBMI2/BF16, GFNI, VAES and more, and a consumer that must refuse such a build on a CPU
        lacking them (nixkernel does, at evaluation) can only check a list someone recorded.
        Nothing here cross-checks the list against `microarch`: the two are stated separately and a
        consumer reads whichever it needs.
      '';
    };

    cores = mkOption {
      type = types.ints.positive;
      example = 16;
      description = ''
        Physical CPU cores on this host -- the number a CPU pinning or quota decision should be
        measured against. No default: required whenever `enable` is true.

        WHY CORES, NOT THREADS. SMT/hyperthreading adds logical THREADS, never additional real
        execution cores -- two threads on one SMT-enabled core contend for the SAME execution
        units, they do not double its throughput. A systemd `CPUQuota=` or a Kubernetes CPU limit
        expressed in units that actually mean "threads" while the operator reading it assumes
        "cores" silently over-subscribes a symmetric host by up to 2x, and gets a DIFFERENT, worse
        answer again on a P/E-asymmetric host (see `coreTypes` below) where the extra logical count
        is not extra capacity of the SAME kind at all. `nixhost`'s own consistency assertion
        (`environments.*.resources.cpu.quotaCores` must not exceed this field, never `threads`) is
        exactly the reason this has to be its own fact instead of being derived from `threads` by
        assuming a fixed SMT ratio that does not hold across hosts with both symmetric-SMT and
        asymmetric-no-SMT members.
      '';
    };

    threads = mkOption {
      type = types.ints.positive;
      example = 32;
      description = ''
        Logical CPUs the kernel actually schedules onto -- what `nproc` reports, and the count
        `/proc/cpuinfo` lists one entry per. No default: required whenever `enable` is true.

        Always `>= cores` (asserted below): SMT only ever ADDS scheduling slots on top of a
        physical core, it can never remove one -- a value below `cores` is not a leaner CPU, it is
        a typo or a swapped field.
      '';
    };

    coreTypes = mkOption {
      type = types.nullOr (
        types.submodule {
          options = {
            performance = mkOption {
              type = coreGroupSubmodule "performance";
              description = "The high-throughput core group (Intel's \"P-cores\").";
            };
            efficiency = mkOption {
              type = coreGroupSubmodule "efficiency";
              description = "The low-power core group (Intel's \"E-cores\").";
            };
          };
        }
      );
      default = null;
      example = literalExpression ''
        {
          performance = { cores = 4; threadsPerCore = 1; };
          efficiency  = { cores = 4; threadsPerCore = 1; };
        }
      '';
      description = ''
        Set only when this host's cores are NOT interchangeable -- Intel's hybrid P-core/E-core
        designs (Alder Lake onward; the Lunar Lake generation additionally drops hyperthreading on
        BOTH groups, so a host built on it has `threadsPerCore = 1` in each). `null` (the default):
        every core is identical -- the ordinary case for an AMD Zen-family desktop/server part with
        uniform SMT, where declaring a single `cores`/`threads` pair already says everything there
        is to say.

        THE CONCRETE FAILURE THIS CLOSES. A CPU pin (`taskset`, a Kubernetes `cpuset` manager) or a
        bare "N cores" quota means something different depending on WHICH physical cores a workload
        actually lands on. A latency-sensitive task pinned onto an efficiency core silently gets a
        fraction of the throughput the identical quota number promises when it lands on a
        performance core instead -- with no error anywhere, just a task that is mysteriously slower
        on one host than an apparently identical quota gets on another. Declaring the split here is
        what lets a scheduling policy elsewhere ask the right question ("give me a performance
        core") instead of a number that silently means two very different things depending on which
        group the scheduler happened to land a task on.

        When set, `performance.cores + efficiency.cores` must equal `cores`, and the sum of each
        group's `cores * threadsPerCore` must equal `threads` -- both checked below, the same
        "do the child envelopes sum to the parent resource" arithmetic `nixhost`'s own design
        charter names as belonging at this level.
      '';
    };

    scheduler = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "bore";
      description = ''
        Which scheduler variant this host's kernel actually runs -- informational, see
        `lib.catalogue.schedulerFlavours` for the variants this catalogue has met and what each one
        means. `null` (the default): not declared.

        Deliberately `nullOr str`, NOT a closed `enum` the way `microarch` above is: unlike the
        four-level x86-64 psABI scheme (one fixed specification several vendors co-author),
        scheduler variants are an open, fast-moving set of out-of-tree patches -- BORE today,
        something else tomorrow -- and this repo has no business gate-keeping a set it cannot see
        the future members of.

        THE CONCRETE FAILURE THIS CLOSES. EEVDF (mainline default since Linux 6.6) and BORE (a
        patch layered ON TOP of it, not a replacement -- see the catalogue's own entry) both expose
        the IDENTICAL `/sys/kernel/debug/sched/features` flag names (`PLACE_LAG`, `RUN_TO_PARITY`,
        ...) with different vruntime accounting underneath. A tool that greps those flag names to
        decide "is this the patched scheduler" gets the same answer on both, and a cross-host audit that
        instead greps `uname -r` for a distro string is one kernel rebuild away from silently lying.
        Declaring the actual flavour here is the one place that fact can live without depending on
        either fragile signal.
      '';
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      # ── arch/microarch consistency ─────────────────────────────────────────────────────────
      # `||` short-circuits left-to-right and NEVER evaluates its right operand once the left is
      # `true` -- so a plain `cfg.arch == "x86_64" || cfg.microarch == null` only forces `cfg.microarch`
      # on an aarch64 host (where the left disjunct is false), and only forces `cfg.arch` at all
      # once something evaluates the expression in the first place. Measured the hard way: with
      # that plain form, `nixcpu.arch = "x86_64"` plus an out-of-catalogue `nixcpu.microarch` value
      # (not even one of the four declared levels) built successfully, because the left disjunct
      # being `true` meant `cfg.microarch` -- and therefore its own `types.enum` check -- was never
      # forced at all. The two `builtins.seq` calls below force `cfg.arch` and `cfg.microarch` to
      # weak head normal form UNCONDITIONALLY, before the short-circuiting `||` ever runs, so an
      # unset `arch` (no default) and an out-of-catalogue `microarch` both surface here regardless
      # of which branch the comparison itself would have taken. `features` rides along (deepSeq,
      # a list of strings is cheap): pure data nobody else reads is otherwise never type-checked,
      # so a malformed flag list would only surface in whichever consumer first reads it.
      {
        assertion = builtins.seq cfg.arch (
          builtins.seq cfg.microarch (
            builtins.deepSeq cfg.features (cfg.arch == "x86_64" || cfg.microarch == null)
          )
        );
        message = ''
          nixcpu.microarch = "${if cfg.microarch == null then "null" else cfg.microarch}" names an
          x86-64 psABI level, but nixcpu.arch = "${cfg.arch}". An x86_64 microarchitecture level on
          a non-x86_64 host is not a valid configuration to converge -- it is a typo (a copy-pasted
          host declaration whose `arch` was updated for the new machine and whose `microarch` was
          not, or the reverse). Either drop `microarch` back to `null` for this aarch64 host, or fix
          `arch` if this really is an x86_64 machine.
        '';
      }

      # ── threads can only ever be >= cores ───────────────────────────────────────────────────
      # `>=` evaluates BOTH operands unconditionally (unlike `||`/`&&`, arithmetic comparison
      # never short-circuits), so this one assertion also guarantees `cores` and `threads` are
      # both genuinely forced -- neither can be left unset while the other happens to be set and
      # go unnoticed.
      {
        assertion = cfg.threads >= cfg.cores;
        message = ''
          nixcpu.threads (${toString cfg.threads}) is less than nixcpu.cores (${toString cfg.cores}).
          SMT/hyperthreading only ever ADDS logical scheduling slots on top of a physical core --
          it can never remove one. A threads count below the core count is not a leaner CPU, it is
          a typo or the two fields swapped.
        '';
      }
    ]
    ++ optionals (cfg.coreTypes != null) [
      {
        assertion = cfg.coreTypes.performance.cores + cfg.coreTypes.efficiency.cores == cfg.cores;
        message = ''
          nixcpu.coreTypes.performance.cores (${toString cfg.coreTypes.performance.cores}) +
          nixcpu.coreTypes.efficiency.cores (${toString cfg.coreTypes.efficiency.cores}) =
          ${toString (cfg.coreTypes.performance.cores + cfg.coreTypes.efficiency.cores)}, which does
          not equal nixcpu.cores (${toString cfg.cores}). The two groups this host declares must
          account for every physical core exactly once -- a mismatch here means either `cores`
          itself is wrong, or one of the two groups is missing cores the host actually has.
        '';
      }
      {
        assertion =
          (cfg.coreTypes.performance.cores * cfg.coreTypes.performance.threadsPerCore)
          + (cfg.coreTypes.efficiency.cores * cfg.coreTypes.efficiency.threadsPerCore) == cfg.threads;
        message = ''
          nixcpu.coreTypes: (performance.cores * performance.threadsPerCore) +
          (efficiency.cores * efficiency.threadsPerCore) =
          ${
            toString (
              (cfg.coreTypes.performance.cores * cfg.coreTypes.performance.threadsPerCore)
              + (cfg.coreTypes.efficiency.cores * cfg.coreTypes.efficiency.threadsPerCore)
            )
          },
          which does not equal nixcpu.threads (${toString cfg.threads}). Every logical thread this
          host schedules onto has to come from one of the two declared groups -- a mismatch here is
          exactly as real a drift as the `cores` sum above, one field over.
        '';
      }
    ];
  };
}
