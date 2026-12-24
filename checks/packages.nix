# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/packages.nix
#
# Property 7 (verbatim from checks/default.nix): explicit CPU capabilities
# resolve to the correct per-plane package contract -- NixOS uses the native
# AMD/Intel microcode option, while system-manager publishes only pacman
# package names. Assembled under `lib.optionals (system == "x86_64-linux")` by
# checks/default.nix, exactly as before.
{
  lib,
  nixosIntelCapabilities,
  nixosAmdCapabilities,
  smIntelCapabilities,
  intelCapabilities,
  nixosPackagesBuildFails,
  smPackagesBuildFails,
  check,
}:
[
  # --- 7. package capabilities: backend-specific realization, never an implicit vendor install
  (check "packages/nixos-intel-microcode-uses-native-option"
    (
      nixosIntelCapabilities.hardware.cpu.intel.updateMicrocode
      && !(nixosIntelCapabilities.hardware.cpu.amd.updateMicrocode or false)
      && nixosIntelCapabilities.nixcpu.packages.bootMicrocode.archPackage == "intel-ucode"
      && nixosIntelCapabilities.nixcpu.packages.bootMicrocode.vendor == "intel"
    )
    "Intel microcode must be selected exactly once and realized through hardware.cpu.intel.updateMicrocode"
  )

  (check "packages/nixos-amd-microcode-uses-native-option"
    (
      nixosAmdCapabilities.hardware.cpu.amd.updateMicrocode
      && !(nixosAmdCapabilities.hardware.cpu.intel.updateMicrocode or false)
      && nixosAmdCapabilities.nixcpu.packages.bootMicrocode.archPackage == "amd-ucode"
      && nixosAmdCapabilities.nixcpu.packages.bootMicrocode.vendor == "amd"
    )
    "AMD microcode must be selected exactly once and realized through hardware.cpu.amd.updateMicrocode"
  )

  (check "packages/diagnostics-resolve-through-nixpkgs" (lib.all
    (name: lib.elem name nixosIntelCapabilities.nixcpu.packages.packageNames)
    [
      "linuxPackages.turbostat"
      "msr-tools"
    ]
  ) "Intel telemetry/MSR capabilities must resolve turbostat and msr-tools through nixpkgs")

  (check "packages/system-manager-publishes-the-same-arch-selection" (lib.all
    (name: lib.elem name smIntelCapabilities.nixarch.packages.pacman)
    [
      "intel-ucode"
      "turbostat"
      "msr-tools"
    ]
  ) "system-manager must publish the selected CPU packages to nixarch's pacman reconciler")

  # Controls for the refusals below: each helper accepts a valid configuration, so they do not pass on a typo.
  (check "packages/nixos-valid-capabilities-build" (
    !(nixosPackagesBuildFails intelCapabilities)
  ) "expected a valid package capability set to build on NixOS, but it failed")
  (check "packages/system-manager-valid-capabilities-evaluate" (
    !(smPackagesBuildFails intelCapabilities)
  ) "expected a valid package capability set to evaluate on system-manager, but it failed")

  (check "packages/microcode-on-a-virtual-machine-fails-the-build" (nixosPackagesBuildFails (
    lib.recursiveUpdate intelCapabilities {
      nixcpu.execution = "virtual-machine";
    }
  )) "a hypervisor owns virtual-machine microcode; a guest must not install a vendor blob")

  (check "packages/telemetry-in-a-container-fails-the-build" (nixosPackagesBuildFails (
    lib.recursiveUpdate intelCapabilities {
      nixcpu = {
        capabilities.microcode.enable = false;
        capabilities.msr.enable = false;
        execution = "container";
      };
    }
  )) "turbostat must not become a default container package")

  (check "packages/msr-without-an-msr-interface-fails-on-both" (
    let
      bad = lib.recursiveUpdate intelCapabilities { nixcpu.msrAvailable = false; };
    in
    nixosPackagesBuildFails bad && smPackagesBuildFails bad
  ) "msr-tools must require an explicitly declared usable MSR interface on every backend")
]
