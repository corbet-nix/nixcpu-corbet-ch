# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/fixtures.nix
#
# Shared fixtures and eval helpers for the nixcpu eval tests. Extracted verbatim
# from checks/default.nix (same bindings, same comments); property files receive
# what they need as explicit plain function arguments.
{
  pkgs,
  lib,
  nixpkgs,
  system,
  nixcpuModule,
  nixcpuNixosPackagesModule,
  nixcpuSystemManagerPackagesModule,
  systemManagerLib,
}:

let
  catalogue = import ../lib/catalogue.nix { };

  evalNixos =
    extraConfig:
    (import (nixpkgs + "/nixos/lib/eval-config.nix") {
      inherit system;
      modules = [
        nixcpuModule
        extraConfig
        {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "none";
            fsType = "tmpfs";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  # NixOS enforces assertions when `system.build.toplevel` is forced, not on a bare read of
  # `config.assertions` (a passive list); forcing toplevel is also what makes an UNSET required
  # option (no `default`, e.g. `arch`/`cores`/`threads`) actually error, since nothing else in this
  # pure-data module would otherwise force it. `seq` reaches the wrapping throw without deep-forcing
  # the whole system closure.
  nixosBuildFails =
    extraConfig:
    !(builtins.tryEval (builtins.seq (evalNixos extraConfig).system.build.toplevel.drvPath true)).success;

  evalNixosPackages =
    extraConfig:
    (import (nixpkgs + "/nixos/lib/eval-config.nix") {
      inherit system;
      modules = [
        nixcpuNixosPackagesModule
        extraConfig
        {
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "none";
            fsType = "tmpfs";
          };
          system.stateVersion = "25.05";
        }
      ];
    }).config;

  nixosPackagesBuildFails =
    extraConfig:
    !(builtins.tryEval (builtins.seq (evalNixosPackages extraConfig).system.build.toplevel.drvPath true))
    .success;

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
      performance = {
        cores = 4;
        threadsPerCore = 1;
      };
      efficiency = {
        cores = 4;
        threadsPerCore = 1;
      };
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
  evalSm =
    extraConfig:
    (systemManagerLib.makeSystemConfig {
      modules = [
        nixcpuModule
        extraConfig
        { nixpkgs.hostPlatform = system; }
      ];
    }).config;

  smBuildFails = extraConfig: !(builtins.tryEval (builtins.seq (evalSm extraConfig) true)).success;

  # The system-manager package backend has a deliberate option-value coupling to nixarch's native
  # package reconciler. The public nixcpu flake does not take nixarch as an input, so this minimal
  # option surface proves the contract without adding a forbidden flake dependency.
  fakeNixarchModule = { lib, ... }: {
    options.nixarch.packages.pacman = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
    };
  };

  evalSmPackages =
    extraConfig:
    (systemManagerLib.makeSystemConfig {
      modules = [
        fakeNixarchModule
        nixcpuSystemManagerPackagesModule
        extraConfig
        { nixpkgs.hostPlatform = system; }
      ];
    }).config;

  smPackagesBuildFails =
    extraConfig: !(builtins.tryEval (builtins.seq (evalSmPackages extraConfig) true)).success;

  smIntelCapabilities = evalSmPackages intelCapabilities;

  # ── The shipped examples: three complete, self-contained stub hosts (their own fileSystems/
  # bootloader stubs) -- each evaluated on its own rather than merged into the fixtures above,
  # which would conflict over the same stub options.
  exampleSymmetric = lib.nixosSystem {
    inherit system;
    modules = [
      nixcpuModule
      ../examples/host/configuration.nix
    ];
  };

  exampleHybrid = lib.nixosSystem {
    inherit system;
    modules = [
      nixcpuModule
      ../examples/hybrid-laptop/configuration.nix
    ];
  };

  exampleAarch64 = lib.nixosSystem {
    inherit system;
    modules = [
      nixcpuModule
      ../examples/aarch64-host/configuration.nix
    ];
  };

  evaluates = cfg: (builtins.tryEval (builtins.seq cfg.config.system.build.toplevel.drvPath true)).success;
in
{
  inherit
    catalogue
    evalNixos
    nixosBuildFails
    evalNixosPackages
    nixosPackagesBuildFails
    check
    symmetricBase
    hybridBase
    aarch64Base
    intelCapabilities
    amdCapabilities
    nixosIntelCapabilities
    nixosAmdCapabilities
    evalSm
    smBuildFails
    fakeNixarchModule
    evalSmPackages
    smPackagesBuildFails
    smIntelCapabilities
    exampleSymmetric
    exampleHybrid
    exampleAarch64
    evaluates
    ;
}
