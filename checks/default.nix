# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/default.nix
#
# EVAL-TIME tests, the same posture as the sibling nixluks/nixfs projects: each test
# evaluates a real configuration through NixOS's own eval-config.nix (or system-manager's
# equivalent) and inspects what the module renders, or whether the build fails. Nothing here boots
# anything.
#
# The claims worth failing CI over:
#
#   1. `arch`, `cores`, and `threads` have no default; enabling nixcpu without all three stated is
#      a hard build failure, never a silent guess -- proven for EACH field independently, and
#      proven that a disabled declaration never forces any of them.
#   2. `nixcpu.microarch` naming an x86-64 psABI level while `nixcpu.arch != "x86_64"` is a hard
#      build failure -- proven BOTH directions: it fires on the mismatch, and stays silent for
#      every combination that is NOT a mismatch (x86_64 with a level set, x86_64 with no level,
#      aarch64 with no level).
#   3. `threads < cores` is a hard build failure; `threads == cores` and `threads > cores` both
#      build fine.
#   4. `coreTypes`, when set, must have its two groups' `cores` sum to the top-level `cores`, and
#      its two groups' `cores * threadsPerCore` sum to the top-level `threads` -- each checked
#      independently, each proven to fire on a mismatch and stay silent when it balances.
#   5. `lib.catalogue.microarchLevels` contains exactly the four x86-64 psABI levels this repo
#      documents, each with the specific feature flags its own description claims, and no
#      `aarch64-*` key at all.
#   6. `microarch`'s type accepts only `lib.catalogue.microarchLevels`' own keys -- a value the
#      catalogue does not define is a build failure by TYPE, before any assertion even runs.
#   7. Explicit CPU capabilities resolve to the correct per-plane package contract: NixOS uses the
#      native AMD/Intel microcode option, while system-manager publishes only pacman package names.
#   8. Both facts backends (NixOS, system-manager) agree on a valid declaration and on each failure mode.
{ pkgs
, lib
, nixpkgs
, system
, nixcpuModule
, nixcpuNixosPackagesModule
, nixcpuSystemManagerPackagesModule
, systemManagerLib
}:

let
  catalogue = import ../lib/catalogue.nix { };

  evalNixos = extraConfig:
    (import (nixpkgs + "/nixos/lib/eval-config.nix") {
      inherit system;
      modules = [
        nixcpuModule
        extraConfig
        {
          boot.loader.grub.enable = false;
          fileSystems."/" = { device = "none"; fsType = "tmpfs"; };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  # NixOS enforces assertions when `system.build.toplevel` is forced, not on a bare read of
  # `config.assertions` (a passive list); forcing toplevel is also what makes an UNSET required
  # option (no `default`, e.g. `arch`/`cores`/`threads`) actually error, since nothing else in this
  # pure-data module would otherwise force it. `seq` reaches the wrapping throw without deep-forcing
  # the whole system closure.
  nixosBuildFails = extraConfig:
    !(builtins.tryEval (builtins.seq (evalNixos extraConfig).system.build.toplevel true)).success;

  evalNixosPackages = extraConfig:
    (import (nixpkgs + "/nixos/lib/eval-config.nix") {
      inherit system;
      modules = [
        nixcpuNixosPackagesModule
        extraConfig
        {
          boot.loader.grub.enable = false;
          fileSystems."/" = { device = "none"; fsType = "tmpfs"; };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  nixosPackagesBuildFails = extraConfig:
    !(builtins.tryEval (builtins.seq (evalNixosPackages extraConfig).system.build.toplevel true)).success;

  check = name: ok: detail: { inherit name ok detail; };

  # ── Fixtures ─────────────────────────────────────────────────────────────────────────────────
  symmetricBase = {
    nixcpu.enable = true;
    nixcpu.arch = "x86_64";
    nixcpu.cores = 16;
    nixcpu.threads = 32;
  };

  hybridBase = {
    nixcpu.enable = true;
    nixcpu.arch = "x86_64";
    nixcpu.cores = 8;
    nixcpu.threads = 8;
    nixcpu.coreTypes = {
      performance = { cores = 4; threadsPerCore = 1; };
      efficiency = { cores = 4; threadsPerCore = 1; };
    };
  };

  aarch64Base = {
    nixcpu.enable = true;
    nixcpu.arch = "aarch64";
    nixcpu.cores = 8;
    nixcpu.threads = 8;
  };

  intelCapabilities = lib.recursiveUpdate hybridBase {
    nixcpu = {
      vendor = "intel";
      execution = "bare-metal";
      msrAvailable = true;
      capabilities = {
        microcode.enable = true;
        telemetry.enable = true;
        msr.enable = true;
      };
    };
  };

  amdCapabilities = lib.recursiveUpdate symmetricBase {
    nixcpu = {
      vendor = "amd";
      execution = "bare-metal";
      msrAvailable = false;
      capabilities = {
        microcode.enable = true;
        telemetry.enable = true;
      };
    };
  };

  nixosIntelCapabilities = evalNixosPackages intelCapabilities;
  nixosAmdCapabilities = evalNixosPackages amdCapabilities;

  # ── system-manager backend -- proves modules/nixcpu.nix's "ONE FILE, EVERY BACKEND" claim ─────
  evalSm = extraConfig:
    (systemManagerLib.makeSystemConfig {
      modules = [
        nixcpuModule
        extraConfig
        { nixpkgs.hostPlatform = system; }
      ];
    }).config;

  smBuildFails = extraConfig:
    !(builtins.tryEval (builtins.seq (evalSm extraConfig) true)).success;

  # The system-manager package backend has a deliberate option-value coupling to nixarch's native
  # package reconciler. The public nixcpu flake does not take nixarch as an input, so this minimal
  # option surface proves the contract without adding a forbidden flake dependency.
  fakeNixarchModule = { lib, ... }: {
    options.nixarch.packages.pacman = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };

  evalSmPackages = extraConfig:
    (systemManagerLib.makeSystemConfig {
      modules = [
        fakeNixarchModule
        nixcpuSystemManagerPackagesModule
        extraConfig
        { nixpkgs.hostPlatform = system; }
      ];
    }).config;

  smPackagesBuildFails = extraConfig:
    !(builtins.tryEval (builtins.seq (evalSmPackages extraConfig) true)).success;

  smIntelCapabilities = evalSmPackages intelCapabilities;

  # ── The shipped examples: three complete, self-contained stub hosts (their own fileSystems/
  # bootloader stubs) -- each evaluated on its own rather than merged into the fixtures above,
  # which would conflict over the same stub options.
  exampleSymmetric = lib.nixosSystem {
    inherit system;
    modules = [ nixcpuModule ../examples/host/configuration.nix ];
  };

  exampleHybrid = lib.nixosSystem {
    inherit system;
    modules = [ nixcpuModule ../examples/hybrid-laptop/configuration.nix ];
  };

  exampleAarch64 = lib.nixosSystem {
    inherit system;
    modules = [ nixcpuModule ../examples/aarch64-host/configuration.nix ];
  };

  evaluates = cfg: (builtins.tryEval (builtins.seq cfg.config.system.build.toplevel true)).success;

  exampleResults = [
    (check "example/symmetric-host-evaluates"
      (evaluates exampleSymmetric)
      "examples/host failed to evaluate -- it is meant to be internally consistent by construction")

    (check "example/hybrid-laptop-evaluates"
      (evaluates exampleHybrid)
      "examples/hybrid-laptop failed to evaluate -- it is meant to be internally consistent by construction")

    (check "example/aarch64-host-evaluates"
      (evaluates exampleAarch64)
      "examples/aarch64-host failed to evaluate -- it is meant to be internally consistent by construction")
  ];

  results = [
    # --- 1. arch/cores/threads have no default; each is independently required -----------------
    (check "arch/unset-fails-the-build"
      (nixosBuildFails { nixcpu.enable = true; nixcpu.cores = 4; nixcpu.threads = 4; })
      "expected an enabled declaration with no arch to fail the build, but it succeeded")

    (check "cores/unset-fails-the-build"
      (nixosBuildFails { nixcpu.enable = true; nixcpu.arch = "x86_64"; nixcpu.threads = 4; })
      "expected an enabled declaration with no cores to fail the build, but it succeeded")

    (check "threads/unset-fails-the-build"
      (nixosBuildFails { nixcpu.enable = true; nixcpu.arch = "x86_64"; nixcpu.cores = 4; })
      "expected an enabled declaration with no threads to fail the build, but it succeeded")

    (check "disabled/nothing-required-even-when-entirely-unset"
      (!(nixosBuildFails { nixcpu.enable = false; }))
      "a disabled module should never force arch/cores/threads to be set -- every assertion is gated on enable")

    (check "valid/symmetric-declaration-builds-fine"
      (!(nixosBuildFails symmetricBase))
      "a complete, internally-consistent symmetric declaration should never fail the build")

    (check "valid/hybrid-declaration-builds-fine"
      (!(nixosBuildFails hybridBase))
      "a complete, internally-consistent hybrid (coreTypes) declaration should never fail the build")

    (check "valid/aarch64-with-no-microarch-builds-fine"
      (!(nixosBuildFails aarch64Base))
      "an aarch64 host declaring no microarch at all should never fail the build")

    # --- 2. arch/microarch consistency, both directions ----------------------------------------
    (check "microarch/x86_64-microarch-on-aarch64-fails-the-build"
      (nixosBuildFails (lib.recursiveUpdate aarch64Base { nixcpu.microarch = "x86_64-v3"; }))
      "expected an x86_64 microarch level declared on an aarch64 host to fail the build, but it succeeded")

    (check "microarch/matching-arch-and-microarch-builds-fine"
      (!(nixosBuildFails (lib.recursiveUpdate symmetricBase { nixcpu.microarch = "x86_64-v3"; })))
      "an x86_64 host declaring an x86_64 microarch level should never fail the build")

    (check "microarch/x86_64-host-with-no-microarch-builds-fine"
      (!(nixosBuildFails symmetricBase))
      "an x86_64 host declaring no microarch at all should never fail the build (microarch is optional)")

    (check "microarch/unknown-level-fails-by-type-before-any-assertion-runs"
      (nixosBuildFails (lib.recursiveUpdate symmetricBase { nixcpu.microarch = "x86_64-v5"; }))
      "expected a microarch level absent from lib.catalogue.microarchLevels to fail the build (a type error, not an assertion), but it succeeded")

    # --- 3. threads >= cores, both directions ---------------------------------------------------
    (check "topology/threads-below-cores-fails-the-build"
      (nixosBuildFails { nixcpu.enable = true; nixcpu.arch = "x86_64"; nixcpu.cores = 8; nixcpu.threads = 4; })
      "expected threads < cores to fail the build, but it succeeded")

    (check "topology/threads-equal-cores-builds-fine"
      (!(nixosBuildFails { nixcpu.enable = true; nixcpu.arch = "x86_64"; nixcpu.cores = 8; nixcpu.threads = 8; }))
      "threads == cores (no SMT) should never fail the build")

    (check "topology/threads-above-cores-builds-fine"
      (!(nixosBuildFails symmetricBase))
      "threads > cores (SMT) should never fail the build")

    # --- 4. coreTypes sum consistency, both fields, both directions -----------------------------
    (check "coreTypes/cores-sum-mismatch-fails-the-build"
      (nixosBuildFails (lib.recursiveUpdate hybridBase {
        nixcpu.coreTypes.performance.cores = 5; # 5 + 4 = 9 != cfg.cores (8)
      }))
      "expected a coreTypes.*.cores sum that disagrees with the top-level cores to fail the build, but it succeeded")

    (check "coreTypes/threads-sum-mismatch-fails-the-build"
      (nixosBuildFails (lib.recursiveUpdate hybridBase {
        nixcpu.coreTypes.performance.threadsPerCore = 2; # (4*2)+(4*1) = 12 != cfg.threads (8)
      }))
      "expected a coreTypes.*.cores*threadsPerCore sum that disagrees with the top-level threads to fail the build, but it succeeded")

    (check "coreTypes/balanced-sums-build-fine"
      (!(nixosBuildFails hybridBase))
      "coreTypes groups that correctly sum to both cores and threads should never fail the build")

    (check "coreTypes/absent-skips-both-sum-assertions-entirely"
      (!(nixosBuildFails symmetricBase))
      "a symmetric host declaring no coreTypes at all must never trip either sum assertion")

    # --- 5. the catalogue itself: exactly four x86-64 levels, the documented feature sets --------
    (check "catalogue/exactly-four-x86_64-levels"
      (lib.sort (a: b: a < b) (lib.attrNames catalogue.microarchLevels)
        == [ "x86_64-v1" "x86_64-v2" "x86_64-v3" "x86_64-v4" ])
      "got: ${builtins.toJSON (lib.attrNames catalogue.microarchLevels)}")

    (check "catalogue/no-aarch64-level-exists"
      (!(lib.any (n: lib.hasPrefix "aarch64" n) (lib.attrNames catalogue.microarchLevels)))
      "the catalogue must never define an aarch64-* level -- see lib/catalogue.nix's own header for why")

    (check "catalogue/v3-requires-avx2-bmi2-fma"
      (lib.all (f: lib.elem f catalogue.microarchLevels."x86_64-v3".requiredFeatures) [ "avx2" "bmi2" "fma" ])
      "got: ${builtins.toJSON catalogue.microarchLevels."x86_64-v3".requiredFeatures}")

    (check "catalogue/v4-requires-avx512f"
      (lib.elem "avx512f" catalogue.microarchLevels."x86_64-v4".requiredFeatures)
      "got: ${builtins.toJSON catalogue.microarchLevels."x86_64-v4".requiredFeatures}")

    (check "catalogue/v1-requires-no-avx-of-any-kind"
      (!(lib.any (f: lib.hasInfix "avx" f) catalogue.microarchLevels."x86_64-v1".requiredFeatures))
      "got: ${builtins.toJSON catalogue.microarchLevels."x86_64-v1".requiredFeatures}")

    (check "catalogue/scheduler-flavours-bore-and-eevdf-share-known-features"
      (catalogue.schedulerFlavours.bore.knownFeatures == catalogue.schedulerFlavours.eevdf.knownFeatures)
      "a BORE kernel exposes the identical sched_features flag names as vanilla EEVDF -- see modules/nixcpu.nix's own `scheduler` option description")

  ]
  ++ lib.optionals (system == "x86_64-linux") [
    # --- 7. package capabilities: backend-specific realization, never an implicit vendor install
    (check "packages/nixos-intel-microcode-uses-native-option"
      (nixosIntelCapabilities.hardware.cpu.intel.updateMicrocode
        && !(nixosIntelCapabilities.hardware.cpu.amd.updateMicrocode or false)
        && nixosIntelCapabilities.nixcpu.packages.bootMicrocode.archPackage == "intel-ucode"
        && nixosIntelCapabilities.nixcpu.packages.bootMicrocode.vendor == "intel")
      "Intel microcode must be selected exactly once and realized through hardware.cpu.intel.updateMicrocode")

    (check "packages/nixos-amd-microcode-uses-native-option"
      (nixosAmdCapabilities.hardware.cpu.amd.updateMicrocode
        && !(nixosAmdCapabilities.hardware.cpu.intel.updateMicrocode or false)
        && nixosAmdCapabilities.nixcpu.packages.bootMicrocode.archPackage == "amd-ucode"
        && nixosAmdCapabilities.nixcpu.packages.bootMicrocode.vendor == "amd")
      "AMD microcode must be selected exactly once and realized through hardware.cpu.amd.updateMicrocode")

    (check "packages/diagnostics-resolve-through-nixpkgs"
      (lib.all (name: lib.elem name nixosIntelCapabilities.nixcpu.packages.packageNames)
        [ "linuxPackages.turbostat" "msr-tools" ])
      "Intel telemetry/MSR capabilities must resolve turbostat and msr-tools through nixpkgs")

    (check "packages/system-manager-publishes-the-same-arch-selection"
      (lib.all (name: lib.elem name smIntelCapabilities.nixarch.packages.pacman)
        [ "intel-ucode" "turbostat" "msr-tools" ])
      "system-manager must publish the selected CPU packages to nixarch's pacman reconciler")

    (check "packages/microcode-on-a-virtual-machine-fails-the-build"
      (nixosPackagesBuildFails (lib.recursiveUpdate intelCapabilities {
        nixcpu.execution = "virtual-machine";
      }))
      "a hypervisor owns virtual-machine microcode; a guest must not install a vendor blob")

    (check "packages/telemetry-in-a-container-fails-the-build"
      (nixosPackagesBuildFails (lib.recursiveUpdate intelCapabilities {
        nixcpu = {
          capabilities.microcode.enable = false;
          capabilities.msr.enable = false;
          execution = "container";
        };
      }))
      "turbostat must not become a default container package")

    (check "packages/msr-without-an-msr-interface-fails-on-both"
      (
        let bad = lib.recursiveUpdate intelCapabilities { nixcpu.msrAvailable = false; };
        in nixosPackagesBuildFails bad && smPackagesBuildFails bad
      )
      "msr-tools must require an explicitly declared usable MSR interface on every backend")

  ]
  ++ [
    # --- 8. facts backend parity: valid + every failure mode agree on both backends -------------
    (check "backend-parity/valid-symmetric-declaration-builds-on-both"
      (!(nixosBuildFails symmetricBase) && !(smBuildFails symmetricBase))
      "a valid symmetric declaration should never fail on either backend")

    (check "backend-parity/valid-hybrid-declaration-builds-on-both"
      (!(nixosBuildFails hybridBase) && !(smBuildFails hybridBase))
      "a valid hybrid declaration should never fail on either backend")

    (check "backend-parity/arch-microarch-mismatch-fails-on-both"
      (
        let bad = lib.recursiveUpdate aarch64Base { nixcpu.microarch = "x86_64-v3"; };
        in nixosBuildFails bad && smBuildFails bad
      )
      "an arch/microarch mismatch should fail identically on both backends")

    (check "backend-parity/threads-below-cores-fails-on-both"
      (
        let bad = { nixcpu.enable = true; nixcpu.arch = "x86_64"; nixcpu.cores = 8; nixcpu.threads = 4; };
        in nixosBuildFails bad && smBuildFails bad
      )
      "threads < cores should fail identically on both backends")

    (check "backend-parity/coreTypes-sum-mismatch-fails-on-both"
      (
        let bad = lib.recursiveUpdate hybridBase { nixcpu.coreTypes.performance.cores = 5; };
        in nixosBuildFails bad && smBuildFails bad
      )
      "a coreTypes cores-sum mismatch should fail identically on both backends")
  ]
  ++ exampleResults;

  failed = builtins.filter (r: !r.ok) results;

  report = lib.concatMapStringsSep "\n" (r: "  - ${r.name}: ${r.detail}") failed;
in
if failed != [ ]
then
  throw ''
    nixcpu eval-tests FAILED (${toString (builtins.length failed)}/${toString (builtins.length results)}):
    ${report}
  ''
else {
  # Depending on `passedCount` forces `results`, so the tests genuinely run under `nix flake check`
  # rather than merely being defined.
  eval-tests = pkgs.runCommand "nixcpu-eval-tests"
    { passedCount = toString (builtins.length results); }
    ''
      echo "all $passedCount nixcpu eval tests passed"
      touch $out
    '';
}
